export type Brand<TValue, TBrand extends string> = TValue & {
  readonly __brand: TBrand;
};

export type PropertyId = Brand<string, "PropertyId">;
export type ReservationId = Brand<string, "ReservationId">;

export type ConnectionState = "online" | "degraded" | "offline";
export type ComplianceState =
  | "missing"
  | "invalid"
  | "ready"
  | "exported"
  | "submitted";

export interface OperationalPulse {
  readonly connection: ConnectionState;
  readonly lastConfirmedSaveAt: string;
  readonly arrivalsRemaining: number;
  readonly roomsNotReady: number;
  readonly complianceReady: number;
  readonly complianceTotal: number;
  readonly complianceDueAt: string;
}

export interface PropertyContext {
  readonly id: PropertyId;
  readonly displayName: string;
  readonly timeZone: "Africa/Casablanca";
  readonly businessDate: string;
}
