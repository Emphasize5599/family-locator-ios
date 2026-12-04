<?php
declare(strict_types=1);

// The relay's only public entry point. web.config sends every request here.
foreach (['ApiError', 'Store', 'Http', 'Auth', 'Pushers', 'Relay'] as $file) {
    require __DIR__ . "/../src/$file.php";
}

$configPath = getenv('AMIDST_RELAY_CONFIG') ?: __DIR__ . '/../config.php';
$cfg = require $configPath;

header('Content-Type: application/json');
header('X-Content-Type-Options: nosniff');
header('Cache-Control: no-store');
header('Referrer-Policy: no-referrer');

$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
// Shared IIS hosting only hands GET and POST to PHP (PUT/DELETE get 405 from the static file handler), so the apps
// send PUT and DELETE as POST with this header. The signed proof covers the real method, so it can't be changed.
$override = strtoupper((string)($_SERVER['HTTP_X_HTTP_METHOD_OVERRIDE'] ?? ''));
if ($method === 'POST' && ($override === 'PUT' || $override === 'DELETE')) {
    $method = $override;
}
// IIS URL Rewrite leaves the original path in UNENCODED_URL and puts the front controller in REQUEST_URI.
$uri = $_SERVER['REQUEST_URI'] ?? '/';
if (($_SERVER['IIS_WasUrlRewritten'] ?? '') === '1' && isset($_SERVER['UNENCODED_URL'])) {
    $uri = $_SERVER['UNENCODED_URL'];
}
$path = parse_url($uri, PHP_URL_PATH) ?: '/';
$base = rtrim($cfg['base_path'] ?? '', '/');
if ($base !== '' && ($path === $base || str_starts_with($path, $base . '/'))) {
    $path = substr($path, strlen($base)) ?: '/';
}
$body = (string)file_get_contents('php://input', false, null, 0, 16385);

try {
    if (strlen($body) > 16384) {
        [$status, $json, $headers] = [413, ['error' => 'body_too_large', 'message' => 'Request body is too large'], []];
    } else {
        [$status, $json, $headers] = (new Amidst\Relay\Relay($cfg))->handle($method, $path, $body, $_SERVER);
    }
} catch (Throwable $e) {
    @file_put_contents(($cfg['data_dir'] ?? sys_get_temp_dir()) . '/relay.log', gmdate('c') . ' fatal: ' . get_class($e) . "\n", FILE_APPEND | LOCK_EX);
    [$status, $json, $headers] = [500, ['error' => 'server_error', 'message' => 'Something went wrong'], []];
}
http_response_code($status);
foreach ($headers as $k => $v) {
    header("$k: $v");
}
if ($json !== null) {
    echo json_encode($json, JSON_UNESCAPED_SLASHES);
}
