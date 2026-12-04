<?php
declare(strict_types=1);

// Creates the relay's own Zood account, used only to look up callers' public keys (Zood's /users/{id} needs a token).
// Run once on a trusted machine: php Relay/tools/create-zood-account.php <output.json> [api base]
// The output holds the account's secret key and password; keep it out of the repo. Upload it to the server's
// App_Data as relay-zood.json (only "username" and "secret_key" are read there).
if ($argc < 2) {
    fwrite(STDERR, "usage: php create-zood-account.php <output.json> [https://api.zood.xyz/1]\n");
    exit(2);
}
$out = $argv[1];
$api = rtrim($argv[2] ?? 'https://api.zood.xyz/1', '/');
if (!str_starts_with($api, 'https://')) {
    fwrite(STDERR, "The Zood API must be HTTPS.\n");
    exit(2);
}
if (file_exists($out)) {
    fwrite(STDERR, "$out already exists; not overwriting an account's keys.\n");
    exit(1);
}

function call(string $method, string $url, ?array $body = null, array $headers = []): array
{
    $ch = curl_init($url);
    $lines = ['Accept: application/json'];
    foreach ($headers as $k => $v) {
        $lines[] = "$k: $v";
    }
    if ($body !== null) {
        $lines[] = 'Content-Type: application/json';
        curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($body, JSON_UNESCAPED_SLASHES));
    }
    curl_setopt_array($ch, [CURLOPT_CUSTOMREQUEST => $method, CURLOPT_HTTPHEADER => $lines, CURLOPT_RETURNTRANSFER => true,
        CURLOPT_PROTOCOLS => CURLPROTO_HTTPS, CURLOPT_TIMEOUT => 30]);
    $r = curl_exec($ch);
    $status = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    if ($r === false || $status >= 300) {
        fwrite(STDERR, "$method $url failed: $status " . substr((string)$r, 0, 300) . "\n");
        exit(1);
    }
    return json_decode((string)$r, true) ?? [];
}

$b64 = 'base64_encode';
$username = 'amidstrelay' . bin2hex(random_bytes(4));
$password = sodium_bin2base64(random_bytes(24), SODIUM_BASE64_VARIANT_URLSAFE_NO_PADDING);
$keypair = sodium_crypto_box_keypair();
$secret = sodium_crypto_box_secretkey($keypair);
$public = sodium_crypto_box_publickey($keypair);
[$ops, $mem] = [30, 67108864];
$salt = random_bytes(16);
$hash = sodium_crypto_pwhash(32, $password, $salt, $ops, $mem, SODIUM_CRYPTO_PWHASH_ALG_ARGON2ID13);
$symmetric = random_bytes(32);
[$n1, $n2] = [random_bytes(24), random_bytes(24)];

$created = call('POST', "$api/users", [
    'username' => $username,
    'public_key' => $b64($public),
    'password_salt' => $b64($salt),
    'password_hash_algorithm' => 'argon2id13',
    'password_hash_operations_limit' => $ops,
    'password_hash_memory_limit' => $mem,
    'wrapped_secret_key' => $b64(sodium_crypto_secretbox($secret, $n1, $hash)),
    'wrapped_secret_key_nonce' => $b64($n1),
    'wrapped_symmetric_key' => $b64(sodium_crypto_secretbox($symmetric, $n2, $hash)),
    'wrapped_symmetric_key_nonce' => $b64($n2),
]);
$id = bin2hex(base64_decode((string)($created['id'] ?? ''), true) ?: '');

$umask = umask(077);
file_put_contents($out, json_encode([
    'username' => $username, 'user_id' => $id, 'secret_key' => $b64($secret), 'public_key' => $b64($public),
    'password' => $password, 'created' => gmdate('c'), 'api' => $api,
], JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES) . "\n");
umask($umask);
echo "Created Zood account $username ($id); keys saved to $out\n";
