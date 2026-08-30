import type {
  AuditEventDraft,
  CommandEnvelope,
  CommandResult,
  IdempotencyKey,
  IdempotencyScope,
  OutboxEventDraft,
} from "./command.js";
import type { RequestContext } from "./context.js";

export interface AuthorizationRequest {
  readonly context: RequestContext;
  readonly action: string;
  readonly resourceType: string;
  readonly resourceReference?: string;
  readonly requiresAssurance?: "multi-factor" | "step-up";
}

/** Deny-by-default. Failure must not be converted into an allow decision. */
export interface AuthorizationPort {
  requireAllowed(request: AuthorizationRequest): Promise<void>;
}

export interface ExistingIdempotentResult<Output> {
  readonly requestFingerprint: string;
  readonly result: CommandResult<Output>;
}

export type IdempotencyLookup<Output> =
  | { readonly disposition: "not-found" }
  | {
      readonly disposition: "match";
      readonly result: CommandResult<Output>;
    }
  | {
      readonly disposition: "conflict";
      readonly storedRequestFingerprint: string;
    };

export interface IdempotencyPort {
  lookup<Output>(
    scope: IdempotencyScope,
    key: IdempotencyKey,
    requestFingerprint: string,
  ): Promise<IdempotencyLookup<Output>>;

  record<Output>(
    scope: IdempotencyScope,
    key: IdempotencyKey,
    requestFingerprint: string,
    result: CommandResult<Output>,
  ): Promise<void>;
}

export interface AuditPort {
  append(event: AuditEventDraft): Promise<void>;
}

export interface OutboxPort {
  append(event: OutboxEventDraft): Promise<void>;
}

/** All ports here must share the same authoritative database transaction. */
export interface CommandTransaction {
  readonly idempotency: IdempotencyPort;
  readonly audit: AuditPort;
  readonly outbox: OutboxPort;
}

export interface TransactionPort {
  run<Output>(
    operation: (transaction: CommandTransaction) => Promise<Output>,
  ): Promise<Output>;
}

export interface CommandHandler<
  Name extends string,
  Version extends number,
  Input,
  Output,
> {
  readonly name: Name;
  readonly version: Version;
  execute(
    context: RequestContext,
    command: CommandEnvelope<Name, Version, Input>,
    transaction: CommandTransaction,
  ): Promise<CommandResult<Output>>;
}
