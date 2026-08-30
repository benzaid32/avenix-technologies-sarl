export type SemanticTone = 'neutral' | 'info' | 'success' | 'warning' | 'danger';

export type ActionStatus = 'ready' | 'attention' | 'blocked';

export interface OperationalAction {
  readonly id: string;
  readonly title: string;
  readonly summary: string;
  readonly detail: string;
  readonly status: ActionStatus;
  readonly statusLabel: string;
  readonly dueLabel: string;
}

export interface PulseItem {
  readonly id: string;
  readonly label: string;
  readonly value: string;
  readonly tone: SemanticTone;
}

export interface DefinitionRowData {
  readonly id: string;
  readonly label: string;
  readonly value: string;
  readonly detail?: string;
  readonly tone?: SemanticTone;
}

