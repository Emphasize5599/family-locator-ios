<?php
declare(strict_types=1);

// Pretend Zood, APNs, Google OAuth, FCM and UnifiedPush for tests/run.php (php -S router script).
// It checks the relay's APNs ES256 and Google RS256 signatures with the test keys, and records every push.
$state = getenv('AMIDST_MOCK_STATE');
$path = parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH);
$method = $_SERVER['REQUEST_METHOD'];
$body = file_get_contents('php://input');
$headers = array_change_key_case(getallheaders(), CASE_LOWER);

function record(string $state, array $r): void
{
    file_put_contents("$state/requests.jsonl", json_encode($r) . "\n", FILE_APPEND | LOCK_EX);
}

function jwtValid(string $jwt, string $publicPem, bool $es256): bool
{
    [$h, $c, $s] = explode('.', $jwt) + ['', '', ''];
    $sig = base64_decode(strtr($s, '-_', '+/'));
    if ($es256) { // raw r||s back to DER for openssl_verify
        $int = fn(string $x) => (ord(ltrim($x, "\0")[0] ?? "\0") & 0x80 ? "\0" : '') . ltrim($x, "\0");
        [$r, $q] = [$int(substr($sig, 0, 32)), $int(substr($sig, 32))];
        $seq = "\x02" . chr(strlen($r)) . $r . "\x02" . chr(strlen($q)) . $q;
        $sig = "\x30" . chr(strlen($seq)) . $seq;
    }
    return openssl_verify("$h.$c", $sig, $publicPem, OPENSSL_ALGO_SHA256) === 1;
}

header('Content-Type: application/json');
// Zood: the relay signs in with the challenge protocol, then looks users up with its token (snake_case JSON).
$zoodAuth = is_file("$state/zood-auth.json") ? json_decode(file_get_contents("$state/zood-auth.json"), true) : [];
$validToken = is_file("$state/zood-token") ? trim(file_get_contents("$state/zood-token")) : null;
if ($path === '/zood/public-key') {
    echo json_encode(['public_key' => $zoodAuth['server_public']]);
    return;
}
if ($method === 'POST' && $path === "/zood/sessions/{$zoodAuth['username']}/challenge") {
    $c = ['challenge' => random_bytes(32), 'creation_date' => gmdate('c')];
    file_put_contents("$state/zood-challenge", json_encode(array_map('base64_encode', $c)));
    echo json_encode(['user' => ['public_key' => $zoodAuth['account_public']], 'challenge' => base64_encode($c['challenge']),
        'creation_date' => base64_encode($c['creation_date'])]);
    return;
}
if ($method === 'POST' && $path === "/zood/sessions/{$zoodAuth['username']}/challenge-response") {
    $expected = json_decode((string)@file_get_contents("$state/zood-challenge"), true) ?? [];
    @unlink("$state/zood-challenge");
    $pair = sodium_crypto_box_keypair_from_secretkey_and_publickey(base64_decode($zoodAuth['server_secret']), base64_decode($zoodAuth['account_public']));
    $in = json_decode($body, true) ?? [];
    $open = fn(string $f) => @sodium_crypto_box_open(base64_decode($in[$f]['cipher_text'] ?? ''), base64_decode($in[$f]['nonce'] ?? '') ?: str_repeat("\0", 24), $pair);
    $ok = $expected && $open('challenge') === base64_decode($expected['challenge']) && $open('creation_date') === base64_decode($expected['creation_date']);
    record($state, ['service' => 'zood-login', 'ok' => $ok]);
    if (!$ok) { http_response_code(401); echo '{"error_code":4}'; return; }
    $token = bin2hex(random_bytes(8));
    file_put_contents("$state/zood-token", $token);
    echo json_encode(['id' => base64_encode(random_bytes(16)), 'access_token' => $token]);
    return;
}
if (preg_match('#^/zood/users/([0-9a-f]{32})$#', $path, $m)) {
    if ($validToken === null || ($headers['x-oscar-access-token'] ?? '') !== $validToken) {
        http_response_code(401);
        echo '{"error_message":"invalid/missing access token","error_code":15}';
        return;
    }
    $users = json_decode(file_get_contents("$state/users.json"), true);
    if (!isset($users[$m[1]])) { http_response_code(404); echo '{}'; return; }
    echo json_encode(['username' => 'user' . substr($m[1], 0, 4), 'public_key' => $users[$m[1]]]);
    return;
}
if (preg_match('#^/apns/3/device/(.+)$#', $path, $m)) {
    $jwt = substr($headers['authorization'] ?? '', 7);
    $ok = jwtValid($jwt, file_get_contents("$state/apns-public.pem"), true);
    record($state, ['service' => 'apns', 'token' => $m[1], 'topic' => $headers['apns-topic'] ?? '', 'type' => $headers['apns-push-type'] ?? '',
        'jwt_ok' => $ok, 'payload' => json_decode($body, true)]);
    if (!$ok) { http_response_code(403); echo '{"reason":"InvalidProviderToken"}'; return; }
    if (str_starts_with($m[1], 'dead')) { http_response_code(410); echo '{"reason":"Unregistered"}'; return; }
    echo '{}';
    return;
}
if ($path === '/oauth/token') {
    parse_str($body, $form);
    $ok = jwtValid($form['assertion'] ?? '', file_get_contents("$state/fcm-public.pem"), false);
    record($state, ['service' => 'oauth', 'jwt_ok' => $ok]);
    if (!$ok) { http_response_code(400); echo '{"error":"invalid_grant"}'; return; }
    echo '{"access_token":"mock-access-token","expires_in":3600}';
    return;
}
if (preg_match('#^/fcm/v1/projects/([^/]+)/messages:send$#', $path, $m)) {
    $msg = json_decode($body, true)['message'] ?? [];
    record($state, ['service' => 'fcm', 'project' => $m[1], 'token' => $msg['token'] ?? '', 'data' => $msg['data'] ?? [],
        'auth_ok' => ($headers['authorization'] ?? '') === 'Bearer mock-access-token', 'priority' => $msg['android']['priority'] ?? '']);
    if (str_starts_with($msg['token'] ?? '', 'dead')) {
        http_response_code(404);
        echo '{"error":{"status":"NOT_FOUND","details":[{"errorCode":"UNREGISTERED"}]}}';
        return;
    }
    echo '{"name":"projects/x/messages/1"}';
    return;
}
if (preg_match('#^/up/(.+)$#', $path, $m)) {
    record($state, ['service' => 'unifiedpush', 'endpoint' => $m[1], 'payload' => json_decode($body, true), 'urgency' => $headers['urgency'] ?? '']);
    if (str_starts_with($m[1], 'dead')) { http_response_code(410); return; }
    http_response_code(201);
    return;
}
http_response_code(404);
echo '{"mock":"no route"}';
