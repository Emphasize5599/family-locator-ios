<?php
declare(strict_types=1);

// End-to-end test of the relay against tests/mock.php. Run: php Relay/tests/run.php
// Starts two local PHP servers (relay on 8091, mocks on 8092) with throwaway keys and data.

$root = dirname(__DIR__);
$tmp = sys_get_temp_dir() . '/amidst-relay-test-' . bin2hex(random_bytes(4));
mkdir("$tmp/state", 0700, true);
mkdir("$tmp/data", 0700, true);

// Throwaway APNs (P-256) and Google (RSA) keys; the mocks verify signatures with the public halves.
$ec = openssl_pkey_new(['curve_name' => 'prime256v1', 'private_key_type' => OPENSSL_KEYTYPE_EC]);
openssl_pkey_export($ec, $ecPem);
file_put_contents("$tmp/data/apns.p8", $ecPem);
file_put_contents("$tmp/state/apns-public.pem", openssl_pkey_get_details($ec)['key']);
$rsa = openssl_pkey_new(['private_key_bits' => 2048, 'private_key_type' => OPENSSL_KEYTYPE_RSA]);
openssl_pkey_export($rsa, $rsaPem);
file_put_contents("$tmp/data/fcm.json", json_encode(['type' => 'service_account', 'client_email' => 'relay@test.iam.gserviceaccount.com',
    'private_key' => $rsaPem, 'token_uri' => 'http://127.0.0.1:8092/oauth/token']));
file_put_contents("$tmp/state/fcm-public.pem", openssl_pkey_get_details($rsa)['key']);

// Fictional Zood users: A sends; B (iPhone + UnifiedPush) and C (Play build) receive; D has a dead token.
$users = [];
$keys = [];
foreach (['a', 'b', 'c', 'd'] as $name) {
    $pair = sodium_crypto_box_keypair();
    $id = bin2hex(random_bytes(16));
    $keys[$name] = ['id' => $id, 'secret' => sodium_crypto_box_secretkey($pair)];
    $users[$id] = base64_encode(sodium_crypto_box_publickey($pair));
}
file_put_contents("$tmp/state/users.json", json_encode($users));

// The relay's own Zood account (Zood only serves /users/{id} with a token) and the mock Zood server's key.
$relayAccount = sodium_crypto_box_keypair();
$zoodServer = sodium_crypto_box_keypair();
file_put_contents("$tmp/data/relay-zood.json", json_encode(['username' => 'amidstrelaytest',
    'secret_key' => base64_encode(sodium_crypto_box_secretkey($relayAccount))]));
file_put_contents("$tmp/state/zood-auth.json", json_encode(['username' => 'amidstrelaytest',
    'account_public' => base64_encode(sodium_crypto_box_publickey($relayAccount)),
    'server_secret' => base64_encode(sodium_crypto_box_secretkey($zoodServer)),
    'server_public' => base64_encode(sodium_crypto_box_publickey($zoodServer))]));

$config = var_export([
    'data_dir' => "$tmp/data", 'base_path' => '', 'zood_api' => 'http://127.0.0.1:8092/zood', 'http2' => false, 'verify_tls' => true,
    'apns' => ['key_path' => "$tmp/data/apns.p8", 'key_id' => 'TESTKEY123', 'team_id' => 'ZQ357M85HS', 'bundle_id' => 'com.bensanzone.amidst',
        'host_production' => 'http://127.0.0.1:8092/apns', 'host_sandbox' => 'http://127.0.0.1:8092/apns'],
    'fcm' => ['service_account_path' => "$tmp/data/fcm.json", 'project_id' => 'amidstpush', 'endpoint' => 'http://127.0.0.1:8092/fcm',
        'token_url' => 'http://127.0.0.1:8092/oauth/token'],
    'unifiedpush' => ['allow_private' => true],
    'limits' => ['pair' => 6, 'pair_window' => 600, 'sender' => 300, 'sender_window' => 3600],
], true);
file_put_contents("$tmp/config.php", "<?php return $config;");

$php = PHP_BINARY;
$env = "AMIDST_RELAY_CONFIG=" . escapeshellarg("$tmp/config.php") . " AMIDST_MOCK_STATE=" . escapeshellarg("$tmp/state");
$servers = [
    proc_open("exec env $env $php -S 127.0.0.1:8092 " . escapeshellarg("$root/tests/mock.php"), [1 => ['file', "$tmp/mock.log", 'a'], 2 => ['file', "$tmp/mock.log", 'a']], $p1),
    proc_open("exec env $env $php -S 127.0.0.1:8091 -t " . escapeshellarg("$root/public") . ' ' . escapeshellarg("$root/public/index.php"), [1 => ['file', "$tmp/relay.log", 'a'], 2 => ['file', "$tmp/relay.log", 'a']], $p2),
];
register_shutdown_function(function () use ($servers) {
    foreach ($servers as $s) { proc_terminate($s); }
});
usleep(600000);

function call(string $method, string $path, ?array $body = null, ?array $as = null, array $override = []): array
{
    global $relayPublic;
    $json = $body === null ? '' : json_encode($body);
    $headers = ['Content-Type: application/json'];
    if ($as !== null) {
        $statement = $override['statement'] ?? implode(' ', [$method, $path, (string)time(), base64_encode(hash('sha256', $json, true)),
            base64_encode($override['rid'] ?? random_bytes(16))]);
        $nonce = random_bytes(SODIUM_CRYPTO_BOX_NONCEBYTES);
        $pair = sodium_crypto_box_keypair_from_secretkey_and_publickey($as['secret'], $relayPublic);
        $headers[] = 'X-Amidst-User: ' . ($override['user'] ?? $as['id']);
        $headers[] = 'X-Amidst-Proof: ' . base64_encode($nonce) . '.' . base64_encode(sodium_crypto_box($statement, $nonce, $pair));
    }
    // Like the apps: IIS on the real host only passes GET and POST to PHP, so PUT and DELETE travel as POST.
    $wire = $method;
    if ($method === 'PUT' || $method === 'DELETE') {
        $headers[] = "X-HTTP-Method-Override: $method";
        $wire = 'POST';
    }
    $ch = curl_init("http://127.0.0.1:8091$path");
    curl_setopt_array($ch, [CURLOPT_CUSTOMREQUEST => $wire, CURLOPT_HTTPHEADER => $headers, CURLOPT_RETURNTRANSFER => true,
        CURLOPT_POSTFIELDS => $override['send_body'] ?? $json]);
    $out = curl_exec($ch);
    $status = curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    curl_close($ch);
    return [$status, json_decode((string)$out, true)];
}

function pushes(string $tmp): array
{
    $f = "$tmp/state/requests.jsonl";
    $lines = is_file($f) ? file($f, FILE_IGNORE_NEW_LINES) : [];
    file_put_contents($f, '');
    return array_map(fn($l) => json_decode($l, true), $lines);
}

$failures = 0;
function check(string $what, bool $ok): void
{
    global $failures;
    echo ($ok ? '  ok    ' : '  FAIL  ') . $what . "\n";
    if (!$ok) { $failures++; }
}

[$s, $info] = call('GET', '/v1/relay');
check('GET /v1/relay publishes a 32-byte public key', $s === 200 && strlen(base64_decode($info['publicKey'] ?? '')) === 32);
$relayPublic = base64_decode($info['publicKey'] ?? '');

$a = $keys['a']; $b = $keys['b']; $c = $keys['c']; $d = $keys['d'];
$dev = fn() => bin2hex(random_bytes(16));
$apnsToken = bin2hex(random_bytes(32));
$locToken = bin2hex(random_bytes(32));
[$s] = call('PUT', "/v1/users/{$b['id']}/devices/" . $dev(), ['service' => 'apns', 'token' => $apnsToken, 'environment' => 'production', 'locationToken' => $locToken], $b);
check('B registers an iPhone (APNs + location push token)', $s === 204);
[$s] = call('PUT', "/v1/users/{$b['id']}/devices/" . $dev(), ['service' => 'unifiedpush', 'endpoint' => 'http://127.0.0.1:8092/up/b-ntfy'], $b);
check('B registers a UnifiedPush phone', $s === 204);
[$s] = call('PUT', "/v1/users/{$c['id']}/devices/" . $dev(), ['service' => 'fcm', 'token' => 'fcm-token-for-c'], $c);
check('C registers a Play-build phone (FCM)', $s === 204);
$logins = array_values(array_filter(pushes($tmp), fn($x) => $x['service'] === 'zood-login'));
check('Relay signed in to Zood once with its own account to look keys up', count($logins) === 1 && $logins[0]['ok']);

$envelope = ['id' => 42, 'cipherText' => base64_encode(random_bytes(120)), 'nonce' => base64_encode(random_bytes(24)), 'sentDate' => time()];
[$s, $r] = call('POST', "/v1/users/{$b['id']}/wake", ['kind' => 'message', 'envelope' => $envelope], $a);
$p = pushes($tmp);
$apns = array_values(array_filter($p, fn($x) => $x['service'] === 'apns'))[0] ?? [];
$up = array_values(array_filter($p, fn($x) => $x['service'] === 'unifiedpush'))[0] ?? [];
check('A wakes B: both of B\'s phones reached', $s === 200 && ($r['delivered'] ?? 0) === 2 && ($r['devices'] ?? 0) === 2);
check('  APNs: alert push, app topic, valid ES256 provider token', ($apns['type'] ?? '') === 'alert' && ($apns['topic'] ?? '') === 'com.bensanzone.amidst' && ($apns['jwt_ok'] ?? false));
check('  APNs: generic text, mutable-content, envelope passed through intact', ($apns['payload']['aps']['mutable-content'] ?? 0) === 1
    && ($apns['payload']['amidst']['envelope']['cipherText'] ?? '') === $envelope['cipherText'] && ($apns['payload']['amidst']['senderId'] ?? '') === base64_encode(hex2bin($a['id'])));
check('  UnifiedPush: high urgency, same envelope', ($up['urgency'] ?? '') === 'high' && ($up['payload']['envelope']['nonce'] ?? '') === $envelope['nonce']);

[$s, $r] = call('POST', "/v1/users/{$b['id']}/wake", ['kind' => 'live-request'], $a);
$p = pushes($tmp);
$apns = array_values(array_filter($p, fn($x) => $x['service'] === 'apns'))[0] ?? [];
check('Live Request to an iPhone uses a location push', $s === 200 && ($apns['type'] ?? '') === 'location'
    && ($apns['topic'] ?? '') === 'com.bensanzone.amidst.location-query' && ($apns['token'] ?? '') === $locToken);

[$s, $r] = call('POST', "/v1/users/{$c['id']}/wake", ['kind' => 'message', 'envelope' => $envelope], $a);
$p = pushes($tmp);
$fcm = array_values(array_filter($p, fn($x) => $x['service'] === 'fcm'))[0] ?? [];
$oauth = array_values(array_filter($p, fn($x) => $x['service'] === 'oauth'))[0] ?? [];
check('A wakes C over FCM: valid RS256 OAuth grant, high priority, data as strings', $s === 200 && ($r['delivered'] ?? 0) === 1
    && ($oauth['jwt_ok'] ?? false) && ($fcm['auth_ok'] ?? false) && ($fcm['priority'] ?? '') === 'high'
    && (json_decode($fcm['data']['envelope'] ?? '', true)['cipherText'] ?? '') === $envelope['cipherText'] && ($fcm['project'] ?? '') === 'amidstpush');

$big = $envelope; $big['cipherText'] = base64_encode(random_bytes(4000));
call('POST', "/v1/users/{$c['id']}/wake", ['kind' => 'message', 'envelope' => $big], $a);
$p = pushes($tmp);
check('An envelope too big for a push is dropped (the app fetches from Zood)', isset($p[0]) && !isset($p[0]['data']['envelope']));

[$s] = call('PUT', "/v1/users/{$d['id']}/devices/" . $dev(), ['service' => 'fcm', 'token' => 'dead-token'], $d);
[$s, $r] = call('POST', "/v1/users/{$d['id']}/wake", ['kind' => 'message'], $a);
[$s2, $r2] = call('POST', "/v1/users/{$d['id']}/wake", ['kind' => 'message'], $a);
pushes($tmp);
check('A dead token is deleted after its first failure', ($r['delivered'] ?? -1) === 0 && ($r['devices'] ?? 0) === 1 && ($r2['devices'] ?? -1) === 0);

echo "Security checks\n";
[$s] = call('PUT', "/v1/users/{$b['id']}/devices/" . $dev(), ['service' => 'fcm', 'token' => 'x'], $a);
check('Registering a phone for someone else\'s account is refused', $s === 401 || $s === 403);
[$s] = call('POST', "/v1/users/{$b['id']}/wake", ['kind' => 'message'], $a, ['user' => $c['id']]);
check('A proof made with A\'s key but claiming to be C is refused', $s === 401);
$rid = random_bytes(16);
call('POST', "/v1/users/{$c['id']}/wake", ['kind' => 'message'], $a, ['rid' => $rid]);
[$s] = call('POST', "/v1/users/{$c['id']}/wake", ['kind' => 'message'], $a, ['rid' => $rid]);
check('Replaying a request ID is refused', $s === 401);
[$s] = call('POST', "/v1/users/{$c['id']}/wake", ['kind' => 'message'], $a, ['send_body' => json_encode(['kind' => 'live-request'])]);
check('A body changed after signing is refused', $s === 401);
$old = implode(' ', ['POST', "/v1/users/{$c['id']}/wake", (string)(time() - 900), base64_encode(hash('sha256', json_encode(['kind' => 'message']), true)), base64_encode(random_bytes(16))]);
[$s] = call('POST', "/v1/users/{$c['id']}/wake", ['kind' => 'message'], $a, ['statement' => $old]);
check('A 15-minute-old proof is refused', $s === 401);
[$s] = call('POST', "/v1/users/{$c['id']}/wake", ['kind' => 'message']);
check('An unsigned request is refused', $s === 401);
[$s] = call('PUT', "/v1/users/{$b['id']}/devices/" . $dev(), ['service' => 'unifiedpush', 'endpoint' => 'ftp://example.com/x'], $b);
check('A non-HTTP UnifiedPush endpoint is refused', $s === 400);
pushes($tmp);
$statuses = [];
for ($i = 0; $i < 6; $i++) {
    [$statuses[]] = call('POST', "/v1/users/{$b['id']}/wake", ['kind' => 'message'], $c);
}
pushes($tmp);
check('The 7th wake of one person within 10 minutes is rate-limited (429)', !in_array(429, array_slice($statuses, 0, 6), true)
    && call('POST', "/v1/users/{$b['id']}/wake", ['kind' => 'message'], $c)[0] === 429);
[$s] = call('DELETE', "/v1/users/{$c['id']}/devices/" . $dev(), null, $c);
check('Unregistering a phone works', $s === 204);

$log = is_file("$tmp/data/relay.log") ? file_get_contents("$tmp/data/relay.log") : '';
check('The relay log never contains tokens or user IDs', !str_contains($log, $apnsToken) && !str_contains($log, 'dead-token') && !str_contains($log, $a['id']));

// Zood expires the relay's token: the next lookup signs in again instead of failing.
file_put_contents("$tmp/state/zood-token", 'expired-elsewhere');
$pair = sodium_crypto_box_keypair();
$e = ['id' => bin2hex(random_bytes(16)), 'secret' => sodium_crypto_box_secretkey($pair)];
$users[$e['id']] = base64_encode(sodium_crypto_box_publickey($pair));
file_put_contents("$tmp/state/users.json", json_encode($users));
pushes($tmp);
[$s] = call('PUT', "/v1/users/{$e['id']}/devices/" . $dev(), ['service' => 'fcm', 'token' => 'fcm-token-for-e'], $e);
$logins = array_values(array_filter(pushes($tmp), fn($x) => $x['service'] === 'zood-login'));
check('Expired relay token: signs in again and the request still succeeds', $s === 204 && count($logins) === 1 && $logins[0]['ok']);

echo $failures === 0 ? "All relay tests passed.\n" : "$failures relay test(s) failed. Logs: $tmp\n";
exit($failures === 0 ? 0 : 1);
