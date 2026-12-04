<?php
declare(strict_types=1);

namespace Amidst\Relay;

/**
 * Proves a request comes from the holder of a Zood account's secret key, without passwords or Zood tokens.
 *
 *   X-Amidst-User:  hex Zood user ID
 *   X-Amidst-Proof: base64(nonce) "." base64(crypto_box(statement, nonce, relayPublicKey, callerSecretKey))
 *   statement     = "<METHOD> <path> <unix seconds> <base64(sha256(body))> <base64(16 random bytes)>"
 */
final class Auth
{
    public const MAX_SKEW = 300;
    public const KEY_CACHE = 86400;

    public function __construct(
        private readonly Store $store,
        private readonly Http $http,
        private readonly string $zoodApi,
        private readonly string $relaySecretKey,
        private readonly ?array $zoodAccount = null,
    ) {}

    /** Returns the verified caller's hex user ID, or throws ApiError. */
    public function verify(string $method, string $path, string $body, array $server): string
    {
        $user = strtolower((string)($server['HTTP_X_AMIDST_USER'] ?? ''));
        $proof = (string)($server['HTTP_X_AMIDST_PROOF'] ?? '');
        if (!preg_match('/^[0-9a-f]{32}$/D', $user) || strlen($proof) > 512 || !preg_match('#^[A-Za-z0-9+/=]+\.[A-Za-z0-9+/=]+$#D', $proof)) {
            throw new ApiError(401, 'missing_proof', 'X-Amidst-User and X-Amidst-Proof are required');
        }
        [$nonceB64, $boxB64] = explode('.', $proof, 2);
        $nonce = base64_decode($nonceB64, true);
        $box = base64_decode($boxB64, true);
        if ($nonce === false || $box === false || strlen($nonce) !== SODIUM_CRYPTO_BOX_NONCEBYTES) {
            throw new ApiError(401, 'bad_proof', 'Malformed proof');
        }

        $statement = $this->open($user, $box, $nonce, refresh: false) ?? $this->open($user, $box, $nonce, refresh: true);
        if ($statement === null) {
            throw new ApiError(401, 'bad_proof', 'Proof does not match this user');
        }
        $parts = explode(' ', $statement);
        if (count($parts) !== 5) {
            throw new ApiError(401, 'bad_proof', 'Malformed statement');
        }
        [$m, $p, $ts, $bodyHash, $requestId] = $parts;
        if ($m !== $method || $p !== $path || !hash_equals(base64_encode(hash('sha256', $body, true)), $bodyHash)) {
            throw new ApiError(401, 'bad_proof', 'Proof is for a different request');
        }
        if (!ctype_digit($ts) || abs(time() - (int)$ts) > self::MAX_SKEW) {
            throw new ApiError(401, 'stale_proof', 'Check the phone\'s clock');
        }
        $rid = base64_decode($requestId, true);
        if ($rid === false || strlen($rid) !== 16 || !$this->store->claimRequestId(base64_encode($rid), 2 * self::MAX_SKEW)) {
            throw new ApiError(401, 'replayed_proof', 'Request ID already used');
        }
        return $user;
    }

    private function open(string $user, string $box, string $nonce, bool $refresh): ?string
    {
        // First try the cached key; on failure, fetch it again once in case the account's key changed.
        $public = $refresh ? $this->fetchPublicKey($user) : ($this->store->cachedPublicKey($user, self::KEY_CACHE)
            ?? $this->fetchPublicKey($user));
        if ($public === null) {
            return null;
        }
        $pair = sodium_crypto_box_keypair_from_secretkey_and_publickey($this->relaySecretKey, $public);
        $opened = sodium_crypto_box_open($box, $nonce, $pair);
        return $opened === false ? null : $opened;
    }

    private function fetchPublicKey(string $user): ?string
    {
        // Zood only answers /users/{id} with an access token, so the relay signs in with its own account.
        $r = $this->zoodGet("/users/$user", $this->zoodToken(false));
        if ($r['status'] === 401) {
            $r = $this->zoodGet("/users/$user", $this->zoodToken(true));
        }
        if ($r['status'] === 404) {
            throw new ApiError(401, 'unknown_user', 'No such Zood user');
        }
        if ($r['status'] !== 200) {
            throw new ApiError(503, 'zood_unavailable', 'Could not reach Zood to check the proof');
        }
        $json = json_decode($r['body'], true) ?: [];
        $key = base64_decode((string)($json['public_key'] ?? $json['publicKey'] ?? ''), true);
        if ($key === false || strlen($key) !== SODIUM_CRYPTO_BOX_PUBLICKEYBYTES) {
            return null;
        }
        $this->store->cachePublicKey($user, $key);
        return $key;
    }

    private function zoodGet(string $path, ?string $token): array
    {
        $headers = ['Accept' => 'application/json'];
        if ($token !== null) {
            $headers['X-Oscar-Access-Token'] = $token;
        }
        return $this->http->request('GET', rtrim($this->zoodApi, '/') . $path, $headers);
    }

    /** The relay account's access token, from the cache or a fresh challenge sign-in. Null when no account is set up. */
    private function zoodToken(bool $refresh): ?string
    {
        if ($this->zoodAccount === null) {
            return null;
        }
        if (!$refresh && ($cached = $this->store->get('zood_token')) !== null) {
            return $cached;
        }
        $username = (string)$this->zoodAccount['username'];
        $secret = base64_decode((string)$this->zoodAccount['secret_key'], true);
        if ($secret === false || strlen($secret) !== SODIUM_CRYPTO_BOX_SECRETKEYBYTES || !preg_match('/^[a-z0-9]{5,32}$/D', $username)) {
            throw new ApiError(503, 'zood_unavailable', 'Relay Zood account is misconfigured');
        }
        $api = rtrim($this->zoodApi, '/');
        $json = ['Accept' => 'application/json', 'Content-Type' => 'application/json'];
        $challenge = $this->http->request('POST', "$api/sessions/$username/challenge", $json, '');
        $serverKey = $this->http->request('GET', "$api/public-key", ['Accept' => 'application/json']);
        if ($challenge['status'] !== 200 || $serverKey['status'] !== 200) {
            throw new ApiError(503, 'zood_unavailable', 'Could not sign in to Zood');
        }
        $c = json_decode($challenge['body'], true) ?: [];
        $serverPublic = base64_decode((string)((json_decode($serverKey['body'], true) ?: [])['public_key'] ?? ''), true);
        if ($serverPublic === false || strlen($serverPublic) !== SODIUM_CRYPTO_BOX_PUBLICKEYBYTES) {
            throw new ApiError(503, 'zood_unavailable', 'Could not sign in to Zood');
        }
        $pair = sodium_crypto_box_keypair_from_secretkey_and_publickey($secret, $serverPublic);
        $seal = static function (string $field) use ($c, $pair): array {
            $nonce = random_bytes(SODIUM_CRYPTO_BOX_NONCEBYTES);
            $plain = base64_decode((string)($c[$field] ?? ''), true) ?: '';
            return ['cipher_text' => base64_encode(sodium_crypto_box($plain, $nonce, $pair)), 'nonce' => base64_encode($nonce)];
        };
        $login = $this->http->request('POST', "$api/sessions/$username/challenge-response", $json,
            json_encode(['challenge' => $seal('challenge'), 'creation_date' => $seal('creation_date')], JSON_UNESCAPED_SLASHES));
        $token = (string)((json_decode($login['body'], true) ?: [])['access_token'] ?? '');
        if ($login['status'] !== 200 || $token === '') {
            throw new ApiError(503, 'zood_unavailable', 'Could not sign in to Zood');
        }
        $this->store->set('zood_token', $token, 6 * 3600);
        return $token;
    }
}
