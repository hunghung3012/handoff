import type { FastifyError, FastifyReply, FastifyRequest } from 'fastify';
import { ZodError } from 'zod';

export type ErrorCode =
  | 'VALIDATION_ERROR'
  | 'UNAUTHORIZED'
  | 'FORBIDDEN'
  | 'ROLE_REQUIRED'
  | 'NOT_FOUND'
  | 'CONFLICT'
  | 'INVALID_TRANSITION'
  | 'PAYLOAD_TOO_LARGE'
  | 'RATE_LIMITED'
  | 'UPSTREAM_ERROR'
  | 'INTERNAL';

const STATUS: Record<ErrorCode, number> = {
  VALIDATION_ERROR: 400,
  UNAUTHORIZED: 401,
  FORBIDDEN: 403,
  ROLE_REQUIRED: 403,
  NOT_FOUND: 404,
  CONFLICT: 409,
  INVALID_TRANSITION: 409,
  PAYLOAD_TOO_LARGE: 413,
  RATE_LIMITED: 429,
  UPSTREAM_ERROR: 502,
  INTERNAL: 500,
};

export class AppError extends Error {
  constructor(
    public readonly code: ErrorCode,
    message: string,
    public readonly details?: unknown,
  ) {
    super(message);
  }
  get status() {
    return STATUS[this.code];
  }
}

/** Định dạng lỗi chung: docs/02-architecture/api-conventions.md */
export function errorHandler(err: FastifyError | Error, req: FastifyRequest, reply: FastifyReply) {
  let e: AppError;
  if (err instanceof AppError) e = err;
  else if (err instanceof ZodError) e = new AppError('VALIDATION_ERROR', 'Dữ liệu không hợp lệ', err.issues);
  else if ((err as FastifyError).validation) e = new AppError('VALIDATION_ERROR', err.message);
  else if ((err as FastifyError).statusCode && (err as FastifyError).statusCode! < 500) {
    // Lỗi của Fastify do request (415 sai content-type, 413 body quá lớn, 400 JSON hỏng): giữ mã HTTP.
    const status = (err as FastifyError).statusCode!;
    return reply.status(status).send({
      error: { code: status === 413 ? 'PAYLOAD_TOO_LARGE' : 'VALIDATION_ERROR', message: err.message, requestId: req.id },
    });
  } else {
    req.log.error(err);
    e = new AppError('INTERNAL', 'Lỗi hệ thống');
  }
  reply.status(e.status).send({
    error: { code: e.code, message: e.message, details: e.details, requestId: req.id },
  });
}
