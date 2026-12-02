<?php
declare(strict_types=1);

namespace Amidst\Relay;

/** An error with an HTTP status and a stable code for the apps. */
final class ApiError extends \RuntimeException
{
    public function __construct(public readonly int $status, public readonly string $code_, string $message, public readonly ?int $retryAfter = null)
    {
        parent::__construct($message);
    }
}
