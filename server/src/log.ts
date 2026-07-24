import pino, { type LoggerOptions } from "pino";

/// Logger config (0044). The desk must log nothing beyond an opaque
/// `originalTransactionId`: JWS bodies, minted keys, and auth headers are
/// redacted and removed, so a leaked log reveals no subscription proof or
/// credential. Exported so a test can assert the redaction actually bites.
export const REDACT_PATHS = [
  "jws",
  "key",
  "*.jws",
  "*.key",
  "req.headers.authorization",
] as const;

export const loggerOptions: LoggerOptions = {
  redact: { paths: [...REDACT_PATHS], remove: true },
};

export function makeLogger(options: LoggerOptions = loggerOptions) {
  return pino(options);
}
