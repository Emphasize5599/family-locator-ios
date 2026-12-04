<?php
declare(strict_types=1);

namespace Amidst\Relay;

/** The relay's endpoints (see Docs/PUSH_RELAY.md). */
final class Relay
{
    public const SERVICES = ['apns', 'fcm', 'unifiedpush'];
    private const ENVELOPE_MAX = 2800; // cipher text bytes; keeps APNs/FCM payloads under 4 KB with room to spare

    private Store $store;
    private Http $http;
    private array $keypair;

    public function __construct(private readonly array $cfg)
    {
        $dir = $cfg['data_dir'];
        if (!is_dir($dir) && !mkdir($dir, 0700, true)) {
            throw new \RuntimeException('cannot create the data folder');
        }
        $this->store = new Store("$dir/relay.sqlite");
        $this->http = new Http($cfg['http2'] ?? true, $cfg['verify_tls'] ?? true);
        $this->keypair = $this->loadKeypair("$dir/relay-keypair.json");
    }

    private function loadKeypair(string $path): array
    {
        $lock = fopen($path . '.lock', 'c');
        if ($lock === false || !flock($lock, LOCK_EX)) {
            throw new \RuntimeException('cannot lock the relay keypair');
        }
        try {
            if (is_file($path)) {
                $stored = json_decode((string)file_get_contents($path), true, flags: JSON_THROW_ON_ERROR);
                $public = base64_decode($stored['publicKey'] ?? '', true);
                $secret = base64_decode($stored['secretKey'] ?? '', true);
                if ($public === false || $secret === false || strlen($public) !== SODIUM_CRYPTO_BOX_PUBLICKEYBYTES
                    || strlen($secret) !== SODIUM_CRYPTO_BOX_SECRETKEYBYTES
                    || !hash_equals($public, sodium_crypto_scalarmult_base($secret))) {
                    throw new \RuntimeException('invalid relay keypair');
                }
                return ['public' => $public, 'secret' => $secret];
            }
            $pair = sodium_crypto_box_keypair();
            $k = ['public' => sodium_crypto_box_publickey($pair), 'secret' => sodium_crypto_box_secretkey($pair)];
            $data = json_encode(['publicKey' => base64_encode($k['public']), 'secretKey' => base64_encode($k['secret'])],
                JSON_THROW_ON_ERROR);
            $temporary = $path . '.' . bin2hex(random_bytes(8)) . '.tmp';
            if (file_put_contents($temporary, $data) !== strlen($data)) {
                @unlink($temporary);
                throw new \RuntimeException('cannot write the relay keypair');
            }
            @chmod($temporary, 0600);
            if (!rename($temporary, $path)) {
                @unlink($temporary);
                throw new \RuntimeException('cannot publish the relay keypair');
            }
            return $k;
        } finally {
            fclose($lock);
        }
    }

    /** @return array{0: int, 1: array<string, mixed>|null, 2: array<string, string>} status, JSON body, extra headers */
    public function handle(string $method, string $path, string $body, array $server): array
    {
        try {
            if ($method === 'GET' && $path === '/v1/relay') {
                return [200, ['publicKey' => base64_encode($this->keypair['public']),
                    'services' => ['apns', 'apns-location', 'fcm', 'unifiedpush'], 'version' => 1], []];
            }
            if (preg_match('#^/v1/users/([0-9a-f]{32})/devices/([0-9a-f]{32})$#', $path, $m) && in_array($method, ['PUT', 'DELETE'], true)) {
                $caller = $this->auth()->verify($method, $path, $body, $server);
                if ($caller !== $m[1]) {
                    throw new ApiError(403, 'not_your_account', 'You can only change your own devices');
                }
                if ($method === 'DELETE') {
                    $this->store->deleteDevice($m[1], $m[2]);
                } else {
                    $this->store->putDevice($m[1], $m[2], $this->validateDevice($this->json($body)));
                }
                return [204, null, []];
            }
            if ($method === 'POST' && preg_match('#^/v1/users/([0-9a-f]{32})/wake$#', $path, $m)) {
                $sender = $this->auth()->verify($method, $path, $body, $server);
                return [200, $this->wake($sender, $m[1], $this->json($body)), []];
            }
            throw new ApiError(404, 'not_found', 'No such endpoint');
        } catch (ApiError $e) {
            $headers = $e->retryAfter ? ['Retry-After' => (string)$e->retryAfter] : [];
            return [$e->status, ['error' => $e->code_, 'message' => $e->getMessage()], $headers];
        }
    }

    private function auth(): Auth
    {
        $account = null;
        $accountPath = $this->cfg['zood_account_path'] ?? ($this->cfg['data_dir'] . '/relay-zood.json');
        if (is_file($accountPath)) {
            $account = json_decode((string)file_get_contents($accountPath), true) ?: null;
        }
        return new Auth($this->store, $this->http, $this->cfg['zood_api'], $this->keypair['secret'], $account);
    }

    private function json(string $body): array
    {
        $d = json_decode($body, true);
        if (!is_array($d)) {
            throw new ApiError(400, 'bad_json', 'Body must be a JSON object');
        }
        return $d;
    }

    private function validateDevice(array $d): array
    {
        $service = $d['service'] ?? '';
        if (!in_array($service, self::SERVICES, true)) {
            throw new ApiError(400, 'bad_service', 'service must be apns, fcm or unifiedpush');
        }
        if ($service === 'apns') {
            $env = $d['environment'] ?? 'production';
            if (!preg_match('/^[0-9a-f]{64,200}$/', (string)($d['token'] ?? '')) || !in_array($env, ['production', 'sandbox'], true)) {
                throw new ApiError(400, 'bad_token', 'apns needs a hex token and environment production or sandbox');
            }
            $loc = $d['locationToken'] ?? null;
            if ($loc !== null && !preg_match('/^[0-9a-f]{64,200}$/', (string)$loc)) {
                throw new ApiError(400, 'bad_token', 'locationToken must be hex');
            }
            return ['service' => 'apns', 'token' => $d['token'], 'locationToken' => $loc, 'environment' => $env];
        }
        if ($service === 'fcm') {
            $t = (string)($d['token'] ?? '');
            if ($t === '' || strlen($t) > 4096 || preg_match('/\s/', $t)) {
                throw new ApiError(400, 'bad_token', 'fcm needs a registration token');
            }
            return ['service' => 'fcm', 'token' => $t];
        }
        $endpoint = (string)($d['endpoint'] ?? '');
        $this->checkEndpoint($endpoint);
        return ['service' => 'unifiedpush', 'token' => $endpoint];
    }

    /** UnifiedPush endpoints are arbitrary URLs, so don't let one point the relay at private networks. */
    private function checkEndpoint(string $url): ?string
    {
        $p = parse_url($url);
        $allowHttp = $this->cfg['unifiedpush']['allow_private'] ?? false;
        if (strlen($url) > 2048 || preg_match('/[\\x00-\\x20\\x7f\\\\\\\\]/', $url)
            || !$p || empty($p['host']) || isset($p['user']) || isset($p['pass']) || isset($p['fragment'])
            || !in_array($p['scheme'] ?? '', $allowHttp ? ['https', 'http'] : ['https'], true)) {
            throw new ApiError(400, 'bad_endpoint', 'endpoint must be an https URL');
        }
        if ($allowHttp) {
            return null;
        }
        $host = $p['host'];
        $port = $p['port'] ?? 443;
        if ($port !== 443 || !preg_match('/^[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$/iD', $host)
            || !str_contains($host, '.') || filter_var($host, FILTER_VALIDATE_IP)
            || preg_match('/^[0-9.]+$/D', $host)) {
            throw new ApiError(400, 'bad_endpoint', 'endpoint must use a public HTTPS hostname on port 443');
        }
        $ips = gethostbynamel($host) ?: [];
        if (!$ips) {
            throw new ApiError(400, 'bad_endpoint', 'endpoint host does not resolve');
        }
        foreach ($ips as $ip) {
            if (!filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_GLOBAL_RANGE)) {
                throw new ApiError(400, 'bad_endpoint', 'endpoint must be on the public internet');
            }
        }
        return $host . ':443:' . implode(',', $ips);
    }

    private function wake(string $sender, string $recipient, array $d): array
    {
        $kind = $d['kind'] ?? '';
        if (!in_array($kind, ['message', 'live-request'], true)) {
            throw new ApiError(400, 'bad_kind', 'kind must be message or live-request');
        }
        $limits = $this->cfg['limits'];
        $buckets = [
            ["pair:$sender:$recipient", $limits['pair'], $limits['pair_window']],
            ["sender:$sender", $limits['sender'], $limits['sender_window']],
            ["recipient:$recipient", $limits['recipient'] ?? 120, $limits['recipient_window'] ?? 600],
        ];
        foreach ($buckets as [$bucket, $n, $window]) {
            $wait = $this->store->hit($bucket, $n, $window);
            if ($wait > 0) {
                throw new ApiError(429, 'rate_limited', 'Too many wake requests', $wait);
            }
        }
        $envelope = $this->envelope($d['envelope'] ?? null);
        $common = ['kind' => $kind, 'senderId' => base64_encode(hex2bin($sender))];
        if ($envelope !== null) {
            $common['envelope'] = $envelope;
        }

        $devices = $this->store->devices($recipient);
        $delivered = 0;
        foreach ($devices as $dev) {
            try {
                $result = $this->deliver($dev, $kind, $common);
            } catch (\Throwable $e) {
                $this->log('delivery failed for ' . $dev['service']);
                continue;
            }
            if ($result->ok) {
                $delivered++;
            } else {
                $this->log("deliver {$dev['service']}: {$result->detail}");
                if ($result->gone) {
                    $this->store->deleteDevice($dev['user_id'], $dev['device_id']);
                }
            }
        }
        return ['delivered' => $delivered, 'devices' => count($devices)];
    }

    private function envelope(mixed $e): ?array
    {
        if (!is_array($e)) {
            return null;
        }
        $cipher = base64_decode((string)($e['cipherText'] ?? ''), true);
        $nonce = base64_decode((string)($e['nonce'] ?? ''), true);
        if ($cipher === false || $nonce === false || $cipher === '' || strlen($nonce) !== SODIUM_CRYPTO_BOX_NONCEBYTES) {
            throw new ApiError(400, 'bad_envelope', 'envelope needs base64 cipherText and nonce');
        }
        if (strlen($cipher) > self::ENVELOPE_MAX) {
            return null; // too big for a push: the app fetches it from Zood instead
        }
        $out = ['cipherText' => base64_encode($cipher), 'nonce' => base64_encode($nonce)];
        if (isset($e['id']) && is_int($e['id'])) {
            $out['id'] = $e['id'];
        }
        if (isset($e['sentDate']) && is_int($e['sentDate'])) {
            $out['sentDate'] = $e['sentDate'];
        }
        return $out;
    }

    private function deliver(array $dev, string $kind, array $common): Delivery
    {
        switch ($dev['service']) {
            case 'apns':
                $apns = new Apns($this->cfg['apns'], $this->http, $this->store);
                if ($kind === 'live-request' && $dev['location_token']) {
                    return $apns->send($dev['location_token'], $dev['environment'], 'location', ['amidst' => $common], locationTopic: true);
                }
                if ($kind === 'live-request') {
                    return $apns->send($dev['token'], $dev['environment'], 'background', ['aps' => ['content-available' => 1], 'amidst' => $common]);
                }
                return $apns->send($dev['token'], $dev['environment'], 'alert', ['aps' => [
                    'alert' => ['title' => 'Amidst', 'body' => 'New activity in Amidst'],
                    'mutable-content' => 1, 'sound' => 'default', 'thread-id' => 'amidst'], 'amidst' => $common]);
            case 'fcm':
                $data = ['kind' => $kind, 'senderId' => $common['senderId']];
                if (isset($common['envelope'])) {
                    $data['envelope'] = json_encode($common['envelope'], JSON_UNESCAPED_SLASHES);
                }
                return (new Fcm($this->cfg['fcm'], $this->http, $this->store))->send($dev['token'], $data);
            default:
                return (new UnifiedPush($this->http))->send($dev['token'], $common, $this->checkEndpoint($dev['token']));
        }
    }

    private function log(string $line): void
    {
        // Errors only, and never tokens, IDs or envelopes (callers pass service names and status codes).
        @file_put_contents($this->cfg['data_dir'] . '/relay.log', gmdate('c') . " $line\n", FILE_APPEND | LOCK_EX);
    }
}
