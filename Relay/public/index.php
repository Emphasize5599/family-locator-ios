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
$path = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) ?: '/';
$base = rtrim($cfg['base_path'] ?? '', '/');
if ($base !== '' && str_starts_with($path, $base)) {
    $path = substr($path, strlen($base)) ?: '/';
}
$body = (string)file_get_contents('php://input', false, null, 0, 16384);

try {
    [$status, $json, $headers] = (new Amidst\Relay\Relay($cfg))->handle($method, $path, $body, $_SERVER);
} catch (Throwable $e) {
    @file_put_contents(($cfg['data_dir'] ?? sys_get_temp_dir()) . '/relay.log', gmdate('c') . ' fatal: ' . get_class($e) . ': ' . $e->getMessage() . "\n", FILE_APPEND);
    [$status, $json, $headers] = [500, ['error' => 'server_error', 'message' => 'Something went wrong'], []];
}
http_response_code($status);
foreach ($headers as $k => $v) {
    header("$k: $v");
}
if ($json !== null) {
    echo json_encode($json, JSON_UNESCAPED_SLASHES);
}
