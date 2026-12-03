<?php
declare(strict_types=1);

namespace Amidst\Relay;

/** Result of one delivery attempt. `gone` means the token is dead and should be deleted. */
final class Delivery
{
    public function __construct(public readonly bool $ok, public readonly bool $gone = false, public readonly string $detail = '') {}
}

/** Builds JWS (ES256/RS256) tokens without a library, as APNs and Google's OAuth need. */
final class Jws
{
    public static function b64url(string $s): string
    {
        return rtrim(strtr(base64_encode($s), '+/', '-_'), '=');
    }

    public static function sign(array $header, array $claims, string $pem, string $alg): string
    {
        $input = self::b64url(json_encode($header)) . '.' . self::b64url(json_encode($claims));
        $key = openssl_pkey_get_private($pem);
        if ($key === false || !openssl_sign($input, $der, $key, OPENSSL_ALGO_SHA256)) {
            throw new \RuntimeException('could not sign with the configured key');
        }
        return $input . '.' . self::b64url($alg === 'ES256' ? self::derToRaw($der) : $der);
    }

    /** openssl produces an ASN.1 DER ECDSA signature; JWS wants the 64-byte r||s. */
    private static function derToRaw(string $der): string
    {
        $offset = 2 + (ord($der[1]) & 0x80 ? (ord($der[1]) & 0x7f) : 0);
        $out = '';
        for ($i = 0; $i < 2; $i++) {
            $len = ord($der[$offset + 1]);
            $int = substr($der, $offset + 2, $len);
            $out .= str_pad(ltrim($int, "\0"), 32, "\0", STR_PAD_LEFT);
            $offset += 2 + $len;
        }
        return $out;
    }
}

/** Apple Push Notification service over HTTP/2 with a token (.p8) key. */
final class Apns
{
    public function __construct(private readonly array $cfg, private readonly Http $http, private readonly Store $store) {}

    private function providerToken(): string
    {
        $cached = $this->store->get('apns_token');
        if ($cached !== null) {
            return $cached;
        }
        $pem = file_get_contents($this->cfg['key_path']);
        $jwt = Jws::sign(['alg' => 'ES256', 'kid' => $this->cfg['key_id']], ['iss' => $this->cfg['team_id'], 'iat' => time()], $pem, 'ES256');
        $this->store->set('apns_token', $jwt, 45 * 60); // Apple wants a token refreshed between 20 and 60 minutes
        return $jwt;
    }

    public function send(string $token, string $environment, string $pushType, array $payload, bool $locationTopic = false): Delivery
    {
        $host = $environment === 'sandbox' ? $this->cfg['host_sandbox'] : $this->cfg['host_production'];
        $topic = $this->cfg['bundle_id'] . ($locationTopic ? '.location-query' : '');
        $headers = [
            'authorization' => 'bearer ' . $this->providerToken(),
            'apns-topic' => $topic,
            'apns-push-type' => $pushType,
            'apns-priority' => $pushType === 'background' ? '5' : '10',
            'apns-expiration' => (string)(time() + 300),
            'content-type' => 'application/json',
        ];
        $r = $this->http->request('POST', rtrim($host, '/') . "/3/device/$token", $headers, json_encode($payload, JSON_UNESCAPED_SLASHES), http2: true);
        if ($r['status'] === 200) {
            return new Delivery(true);
        }
        $reason = (string)(json_decode($r['body'], true)['reason'] ?? '');
        if ($r['status'] === 403 && in_array($reason, ['ExpiredProviderToken', 'InvalidProviderToken'], true)) {
            $this->store->set('apns_token', '', -1);
        }
        $gone = $r['status'] === 410 || in_array($reason, ['BadDeviceToken', 'Unregistered', 'DeviceTokenNotForTopic'], true);
        return new Delivery(false, $gone, "apns {$r['status']} $reason");
    }
}

/** Firebase Cloud Messaging HTTP v1, authenticated with a service account. */
final class Fcm
{
    public function __construct(private readonly array $cfg, private readonly Http $http, private readonly Store $store) {}

    private function accessToken(): string
    {
        $cached = $this->store->get('fcm_token');
        if ($cached !== null) {
            return $cached;
        }
        $sa = json_decode((string)file_get_contents($this->cfg['service_account_path']), true);
        $tokenUri = $this->cfg['token_url'] ?? $sa['token_uri'];
        $now = time();
        $assertion = Jws::sign(['alg' => 'RS256', 'typ' => 'JWT'], [
            'iss' => $sa['client_email'], 'scope' => 'https://www.googleapis.com/auth/firebase.messaging',
            'aud' => $tokenUri, 'iat' => $now, 'exp' => $now + 3600,
        ], $sa['private_key'], 'RS256');
        $r = $this->http->request('POST', $tokenUri, ['Content-Type' => 'application/x-www-form-urlencoded'],
            http_build_query(['grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer', 'assertion' => $assertion]));
        $data = json_decode($r['body'], true);
        if ($r['status'] !== 200 || empty($data['access_token'])) {
            throw new \RuntimeException("fcm oauth {$r['status']}");
        }
        $this->store->set('fcm_token', $data['access_token'], max(60, (int)($data['expires_in'] ?? 3600) - 300));
        return $data['access_token'];
    }

    /** @param array<string, string> $data FCM data values must be strings */
    public function send(string $token, array $data): Delivery
    {
        $url = rtrim($this->cfg['endpoint'], '/') . "/v1/projects/{$this->cfg['project_id']}/messages:send";
        $body = ['message' => ['token' => $token, 'data' => $data, 'android' => ['priority' => 'high', 'ttl' => '300s']]];
        $r = $this->http->request('POST', $url, ['Authorization' => 'Bearer ' . $this->accessToken(), 'Content-Type' => 'application/json'],
            json_encode($body, JSON_UNESCAPED_SLASHES));
        if ($r['status'] === 200) {
            return new Delivery(true);
        }
        $err = json_decode($r['body'], true)['error'] ?? [];
        $code = (string)($err['details'][0]['errorCode'] ?? $err['status'] ?? '');
        if ($r['status'] === 401) {
            $this->store->set('fcm_token', '', -1);
        }
        $gone = $r['status'] === 404 || $code === 'UNREGISTERED'
            || ($code === 'INVALID_ARGUMENT' && str_contains((string)($err['message'] ?? ''), 'registration token'));
        return new Delivery(false, $gone, "fcm {$r['status']} $code");
    }
}

/** UnifiedPush: an HTTP POST to the endpoint the user's distributor (for example ntfy) handed the app. */
final class UnifiedPush
{
    public function __construct(private readonly Http $http) {}

    public function send(string $endpoint, array $payload, ?string $pinnedHost): Delivery
    {
        $r = $this->http->request('POST', $endpoint, ['Content-Type' => 'application/json', 'TTL' => '300', 'Urgency' => 'high'],
            json_encode($payload, JSON_UNESCAPED_SLASHES), timeout: 6, pinnedHost: $pinnedHost);
        if ($r['status'] >= 200 && $r['status'] < 300) {
            return new Delivery(true);
        }
        return new Delivery(false, in_array($r['status'], [404, 410], true), "unifiedpush {$r['status']}");
    }
}
