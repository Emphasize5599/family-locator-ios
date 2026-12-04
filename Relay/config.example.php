<?php
// Copy to config.php next to src/ on the server (never commit the real one). Paths are on the server.
return [
    'data_dir' => __DIR__ . '/data',              // relay.sqlite, relay-keypair.json, relay.log; must not be web-reachable
    'base_path' => '',                            // set if the relay lives in a subfolder, e.g. '/relay'
    'zood_api' => 'https://api.zood.xyz/1',
    'zood_account_path' => __DIR__ . '/data/relay-zood.json', // from tools/create-zood-account.php; Zood needs a token for key lookups
    'http2' => true,                              // APNs requires HTTP/2
    'verify_tls' => true,
    'apns' => [
        'key_path' => __DIR__ . '/data/apns.p8',
        'key_id' => 'APNS_KEY_ID',
        'team_id' => 'ZQ357M85HS',
        'bundle_id' => 'com.bensanzone.amidst',
        'host_production' => 'https://api.push.apple.com',
        'host_sandbox' => 'https://api.sandbox.push.apple.com',
    ],
    'fcm' => [
        'service_account_path' => __DIR__ . '/data/fcm.json',
        'project_id' => 'amidstpush',
        'endpoint' => 'https://fcm.googleapis.com',
    ],
    'unifiedpush' => ['allow_private' => false], // true only for local tests
    'limits' => ['pair' => 30, 'pair_window' => 600, 'sender' => 300, 'sender_window' => 3600],
];
