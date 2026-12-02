<?php
declare(strict_types=1);

namespace Amidst\Relay;

use PDO;

/** SQLite storage: registered phones, cached Zood public keys, seen request IDs, rate-limit counters, tokens. */
final class Store
{
    public const MAX_DEVICES_PER_USER = 5;
    private PDO $db;

    public function __construct(string $path)
    {
        $this->db = new PDO('sqlite:' . $path, null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
        $this->db->exec('PRAGMA journal_mode = WAL; PRAGMA busy_timeout = 5000;');
        $this->db->exec(<<<'SQL'
            CREATE TABLE IF NOT EXISTS devices (
                user_id TEXT NOT NULL, device_id TEXT NOT NULL, service TEXT NOT NULL, token TEXT NOT NULL,
                location_token TEXT, environment TEXT, updated_at INTEGER NOT NULL,
                PRIMARY KEY (user_id, device_id));
            CREATE TABLE IF NOT EXISTS public_keys (user_id TEXT PRIMARY KEY, public_key BLOB NOT NULL, fetched_at INTEGER NOT NULL);
            CREATE TABLE IF NOT EXISTS seen_requests (request_id TEXT PRIMARY KEY, seen_at INTEGER NOT NULL);
            CREATE TABLE IF NOT EXISTS rate (bucket TEXT PRIMARY KEY, window_start INTEGER NOT NULL, count INTEGER NOT NULL);
            CREATE TABLE IF NOT EXISTS kv (k TEXT PRIMARY KEY, v TEXT NOT NULL, expires_at INTEGER NOT NULL);
            SQL);
    }

    // MARK: Devices

    public function putDevice(string $user, string $device, array $d): void
    {
        $this->db->beginTransaction();
        $q = $this->db->prepare('INSERT INTO devices VALUES (?,?,?,?,?,?,?)
            ON CONFLICT(user_id, device_id) DO UPDATE SET service=excluded.service, token=excluded.token,
            location_token=excluded.location_token, environment=excluded.environment, updated_at=excluded.updated_at');
        $q->execute([$user, $device, $d['service'], $d['token'], $d['locationToken'] ?? null, $d['environment'] ?? null, time()]);
        // A phone that reinstalls gets a new device ID; keep only the newest few per user.
        $this->db->prepare('DELETE FROM devices WHERE user_id = ? AND device_id NOT IN
            (SELECT device_id FROM devices WHERE user_id = ? ORDER BY updated_at DESC LIMIT ' . self::MAX_DEVICES_PER_USER . ')')
            ->execute([$user, $user]);
        // The same token can't belong to two accounts (sign-out without unregistering).
        $this->db->prepare('DELETE FROM devices WHERE token = ? AND NOT (user_id = ? AND device_id = ?)')
            ->execute([$d['token'], $user, $device]);
        $this->db->commit();
    }

    public function deleteDevice(string $user, string $device): void
    {
        $this->db->prepare('DELETE FROM devices WHERE user_id = ? AND device_id = ?')->execute([$user, $device]);
    }

    public function deleteToken(string $token): void
    {
        $this->db->prepare('DELETE FROM devices WHERE token = ? OR location_token = ?')->execute([$token, $token]);
    }

    /** @return list<array<string, mixed>> */
    public function devices(string $user): array
    {
        $q = $this->db->prepare('SELECT * FROM devices WHERE user_id = ?');
        $q->execute([$user]);
        return $q->fetchAll(PDO::FETCH_ASSOC);
    }

    // MARK: Zood public keys

    public function cachedPublicKey(string $user, int $maxAge): ?string
    {
        $q = $this->db->prepare('SELECT public_key FROM public_keys WHERE user_id = ? AND fetched_at > ?');
        $q->execute([$user, time() - $maxAge]);
        $v = $q->fetchColumn();
        return $v === false ? null : (string)$v;
    }

    public function cachePublicKey(string $user, string $key): void
    {
        $q = $this->db->prepare('INSERT OR REPLACE INTO public_keys VALUES (?,?,?)');
        $q->bindValue(1, $user);
        $q->bindValue(2, $key, PDO::PARAM_LOB);
        $q->bindValue(3, time(), PDO::PARAM_INT);
        $q->execute();
    }

    // MARK: Replay protection and rate limits

    /** False when this request ID was already used within the window. */
    public function claimRequestId(string $id, int $window): bool
    {
        $this->db->prepare('DELETE FROM seen_requests WHERE seen_at < ?')->execute([time() - $window]);
        $q = $this->db->prepare('INSERT OR IGNORE INTO seen_requests VALUES (?, ?)');
        $q->execute([$id, time()]);
        return $q->rowCount() === 1;
    }

    /** Counts one event in a fixed window; returns seconds to wait when over the limit, or 0. */
    public function hit(string $bucket, int $limit, int $window): int
    {
        $now = time();
        $this->db->beginTransaction();
        $q = $this->db->prepare('SELECT window_start, count FROM rate WHERE bucket = ?');
        $q->execute([$bucket]);
        $row = $q->fetch(PDO::FETCH_ASSOC);
        if (!$row || $row['window_start'] <= $now - $window) {
            $this->db->prepare('INSERT OR REPLACE INTO rate VALUES (?,?,1)')->execute([$bucket, $now]);
            $this->db->commit();
            return 0;
        }
        if ($row['count'] >= $limit) {
            $this->db->commit();
            return max(1, $row['window_start'] + $window - $now);
        }
        $this->db->prepare('UPDATE rate SET count = count + 1 WHERE bucket = ?')->execute([$bucket]);
        $this->db->commit();
        return 0;
    }

    // MARK: Small cache (provider tokens)

    public function get(string $k): ?string
    {
        $q = $this->db->prepare('SELECT v FROM kv WHERE k = ? AND expires_at > ?');
        $q->execute([$k, time()]);
        $v = $q->fetchColumn();
        return $v === false ? null : (string)$v;
    }

    public function set(string $k, string $v, int $ttl): void
    {
        $this->db->prepare('INSERT OR REPLACE INTO kv VALUES (?,?,?)')->execute([$k, $v, time() + $ttl]);
    }
}
