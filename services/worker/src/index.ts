declare const workerIdentifier: unique symbol;

export type WorkerIdentifier<Name extends string> = string & {
  readonly [workerIdentifier]: Name;
};

export type DeliveryId = WorkerIdentifier<"DeliveryId">;
export type OutboxEventId = WorkerIdentifier<"OutboxEventId">;
export type OrganizationId = WorkerIdentifier<"OrganizationId">;
export type PropertyId = WorkerIdentifier<"PropertyId">;
export type CorrelationId = WorkerIdentifier<"CorrelationId">;
export type CausationId = WorkerIdentifier<"CausationId">;
export type WorkloadPrincipalId = WorkerIdentifier<"WorkloadPrincipalId">;
export type JobClaimToken = WorkerIdentifier<"JobClaimToken">;

/** Parsed from a bounded queue message; still untrusted routing input. */
export interface QueueDelivery {
  readonly deliveryId: DeliveryId;
  readonly outboxEventId: OutboxEventId;
  readonly receivedAt: string;
  readonly attempt: number;
}

/** Loaded from private authoritative persistence, not accepted from the queue. */
export interface TrustedOutboxEvent {
  readonly eventId: OutboxEventId;
  readonly eventType: string;
  readonly schemaVersion: number;
  readonly organizationId: OrganizationId;
  readonly propertyId: PropertyId;
  readonly aggregateType: string;
  readonly aggregateReference: string;
  readonly aggregateVersion: number;
  readonly correlationId: CorrelationId;
  readonly causationId: CausationId;
  readonly authoritativeInputReference: string;
  readonly createdAt: string;
}

/** Established by verified workload identity, never a shared static API key. */
export interface AuthenticatedWorkloadPrincipal {
  readonly principalId: WorkloadPrincipalId;
  readonly authenticatedAt: string;
  readonly allowedEventTypes: readonly string[];
}

export type JobOutcome =
  | { readonly status: "completed"; readonly resultReference?: string }
  | { readonly status: "duplicate"; readonly resultReference?: string }
  | { readonly status: "retry"; readonly safeReasonCode: string }
  | { readonly status: "quarantined"; readonly safeReasonCode: string };

export type JobClaim =
  | {
      readonly disposition: "claimed";
      /** Monotonic fencing token; a stale or expired claimant cannot commit. */
      readonly claimToken: JobClaimToken;
      readonly leaseExpiresAt: string;
    }
  | {
      readonly disposition: "already-completed";
      readonly previousOutcome: JobOutcome;
    }
  | {
      readonly disposition: "busy";
      readonly retryAfter: string;
    };

export interface JobLedgerPort {
  claim(
    event: TrustedOutboxEvent,
    handlerName: string,
    handlerVersion: number,
  ): Promise<JobClaim>;
  complete(
    event: TrustedOutboxEvent,
    claimToken: JobClaimToken,
    outcome: JobOutcome,
  ): Promise<void>;
}

export interface TrustedOutboxStore {
  load(eventId: OutboxEventId): Promise<TrustedOutboxEvent | undefined>;
}

export interface WorkerAuditEventDraft {
  readonly eventType: string;
  readonly sourceEventId: OutboxEventId;
  readonly organizationId: OrganizationId;
  readonly propertyId: PropertyId;
  readonly workloadPrincipalId: WorkloadPrincipalId;
  readonly handlerName: string;
  readonly handlerVersion: number;
  readonly outcome: JobOutcome["status"];
  readonly safeReasonCode?: string;
  readonly correlationId: CorrelationId;
  readonly causationId: CausationId;
}

export interface WorkerOutboxEventDraft {
  readonly eventType: string;
  readonly organizationId: OrganizationId;
  readonly propertyId: PropertyId;
  readonly sourceEventId: OutboxEventId;
  readonly resultReference: string;
  readonly correlationId: CorrelationId;
  readonly causationId: CausationId;
}

export interface WorkerAuditPort {
  append(event: WorkerAuditEventDraft): Promise<void>;
}

export interface WorkerOutboxPort {
  append(event: WorkerOutboxEventDraft): Promise<void>;
}

/** Claim/result, audit, and resulting outbox state share one transaction. */
export interface WorkerTransaction {
  readonly jobs: JobLedgerPort;
  readonly audit: WorkerAuditPort;
  readonly outbox: WorkerOutboxPort;
}

export interface WorkerTransactionPort {
  run<Output>(
    operation: (transaction: WorkerTransaction) => Promise<Output>,
  ): Promise<Output>;
}

export interface WorkerExecutionContext {
  readonly principal: AuthenticatedWorkloadPrincipal;
  readonly delivery: QueueDelivery;
}

export interface VersionedJobHandler {
  readonly eventType: string;
  readonly schemaVersion: number;
  readonly handlerName: string;
  readonly handlerVersion: number;
  handle(
    context: WorkerExecutionContext,
    event: TrustedOutboxEvent,
  ): Promise<JobOutcome>;
}

export interface QueueAdapter {
  receive(): Promise<QueueDelivery | undefined>;
  acknowledge(delivery: QueueDelivery): Promise<void>;
  retry(delivery: QueueDelivery, safeReasonCode: string): Promise<void>;
  quarantine(delivery: QueueDelivery, safeReasonCode: string): Promise<void>;
}

export interface WorkerRuntime {
  readonly readiness: "not-configured";
}

export class WorkerNotConfiguredError extends Error {
  override readonly name = "WorkerNotConfiguredError";

  constructor() {
    super(
      "The Avenix worker is a planning scaffold and has no approved queue, " +
        "outbox, tenancy, job-ledger, audit, or artifact adapter.",
    );
  }
}

/** Fails closed so this package cannot acknowledge or process messages. */
export function createWorkerRuntime(): WorkerRuntime {
  throw new WorkerNotConfiguredError();
}
