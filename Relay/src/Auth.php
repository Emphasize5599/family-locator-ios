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
        $r = $this->http->request('GET', rtrim($this->zoodApi, '/') . "/users/$user", ['Accept' => 'application/json']);
        if ($r['status'] === 404) {
            throw new ApiError(401, 'unknown_user', 'No such Zood user');
        }
        if ($r['status'] !== 200) {
            throw new ApiError(503, 'zood_unavailable', 'Could not reach Zood to check the proof');
        }
        $key = base64_decode((string)(json_decode($r['body'], true)['publicKey'] ?? ''), true);
        if ($key === false || strlen($key) !== SODIUM_CRYPTO_BOX_PUBLICKEYBYTES) {
            return null;
        }
        $this->store->cachePublicKey($user, $key);
        return $key;
    }
}
