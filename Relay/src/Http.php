<?php
declare(strict_types=1);

namespace Amidst\Relay;

/** Outgoing HTTPS requests (Zood, APNs, FCM, UnifiedPush) with curl. */
final class Http
{
    public function __construct(private readonly bool $http2 = true, private readonly bool $verifyTls = true) {}

    /**
     * @param array<string, string> $headers
     * @return array{status: int, body: string, headers: array<string, string>}
     */
    public function request(string $method, string $url, array $headers = [], ?string $body = null, bool $http2 = false, int $timeout = 15, ?string $pinnedHost = null): array
    {
        $ch = curl_init($url);
        $lines = [];
        foreach ($headers as $k => $v) {
            $lines[] = "$k: $v";
        }
        $responseHeaders = [];
        $responseBody = '';
        curl_setopt_array($ch, [
            CURLOPT_CUSTOMREQUEST => $method,
            CURLOPT_HTTPHEADER => $lines,
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_TIMEOUT => $timeout,
            CURLOPT_CONNECTTIMEOUT => 8,
            CURLOPT_FOLLOWLOCATION => false,
            CURLOPT_PROTOCOLS => CURLPROTO_HTTPS | CURLPROTO_HTTP,
            CURLOPT_SSL_VERIFYPEER => $this->verifyTls,
            CURLOPT_SSL_VERIFYHOST => $this->verifyTls ? 2 : 0,
            CURLOPT_HTTP_VERSION => ($http2 && $this->http2) ? CURL_HTTP_VERSION_2_0 : CURL_HTTP_VERSION_1_1,
            CURLOPT_WRITEFUNCTION => static function ($c, string $chunk) use (&$responseBody): int {
                if (strlen($responseBody) + strlen($chunk) > 65536) {
                    return 0;
                }
                $responseBody .= $chunk;
                return strlen($chunk);
            },
            CURLOPT_HEADERFUNCTION => function ($c, string $line) use (&$responseHeaders): int {
                $parts = explode(':', $line, 2);
                if (count($parts) === 2) {
                    $responseHeaders[strtolower(trim($parts[0]))] = trim($parts[1]);
                }
                return strlen($line);
            },
        ]);
        if ($pinnedHost !== null) {
            curl_setopt_array($ch, [
                CURLOPT_RESOLVE => [$pinnedHost],
                CURLOPT_PROXY => '',
                CURLOPT_PROTOCOLS => CURLPROTO_HTTPS,
                CURLOPT_SSL_VERIFYPEER => true,
                CURLOPT_SSL_VERIFYHOST => 2,
            ]);
        }
        if ($body !== null) {
            curl_setopt($ch, CURLOPT_POSTFIELDS, $body);
        }
        $out = curl_exec($ch);
        $status = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        $errorCode = curl_errno($ch);
        curl_close($ch);
        if ($out === false) {
            throw new \RuntimeException('Outbound request failed (curl ' . $errorCode . ')');
        }
        return ['status' => $status, 'body' => $responseBody, 'headers' => $responseHeaders];
    }
}
