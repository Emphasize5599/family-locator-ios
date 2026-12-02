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
if (preg_match('#^/zood/users/([0-9a-f]{32})$#', $path, $m)) {
    $users = json_decode(file_get_contents("$state/users.json"), true);
    if (!isset($users[$m[1]])) { http_response_code(404); echo '{}'; return; }
    echo json_encode(['username' => 'user' . substr($m[1], 0, 4), 'publicKey' => $users[$m[1]]]);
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
