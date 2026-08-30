import type { DefinitionRowData, OperationalAction, PulseItem } from '@/types/operations';

export const pulseItems: readonly PulseItem[] = [
  { id: 'arrivals', label: 'Arrivées restantes', value: '3', tone: 'info' },
  { id: 'rooms', label: 'Chambres non prêtes', value: '2', tone: 'warning' },
  { id: 'stdn', label: 'Fiches prêtes pour contrôle', value: '14 / 17', tone: 'warning' },
] as const;

export const operationalActions: readonly OperationalAction[] = [
  {
    id: 'rooms-not-ready',
    title: 'Préparer les chambres 04 et 07',
    summary: "Leur état n’est pas encore confirmé pour les arrivées de démonstration.",
    detail:
      "Confirmer l’état avec l’équipe de réception avant de considérer ces chambres comme disponibles. Aucun changement n’est exécuté depuis ce prototype.",
    status: 'attention',
    statusLabel: 'À vérifier',
    dueLabel: 'Avant 15:00',
  },
  {
    id: 'occupant-fields',
    title: 'Compléter 3 fiches synthétiques',
    summary: 'Des champs requis manquent dans le jeu de démonstration.',
    detail:
      "Ouvrir la future file de conformité sur le web, corriger chaque exception, puis demander une nouvelle validation. Aucune identité réelle n’est présente ici.",
    status: 'blocked',
    statusLabel: 'Bloquant',
    dueLabel: 'Avant la revue STDN',
  },
  {
    id: 'review-export',
    title: "Relire l’export STDN de démonstration",
    summary: 'La préparation est distincte du dépôt et de l’acceptation.',
    detail:
      "Un responsable autorisé devra contrôler un futur instantané figé, son modèle et ses exceptions avant génération. Le dépôt restera humain tant qu’aucune interface officielle autorisée n’existe.",
    status: 'ready',
    statusLabel: 'Prêt à relire',
    dueLabel: 'Échéance simulée 08:00',
  },
] as const;

export const movementRows: readonly DefinitionRowData[] = [
  {
    id: 'arrivals',
    label: 'Arrivées',
    value: '3 restantes',
    detail: 'Séjours synthétiques attendus aujourd’hui',
    tone: 'info',
  },
  {
    id: 'departures',
    label: 'Départs',
    value: '1 restant',
    detail: 'Aucun solde ou paiement n’est représenté',
    tone: 'neutral',
  },
  {
    id: 'readiness',
    label: 'État des chambres',
    value: '2 à confirmer',
    detail: 'La disponibilité commerciale ne doit pas être déduite de ce prototype',
    tone: 'warning',
  },
] as const;

export const complianceRows: readonly DefinitionRowData[] = [
  {
    id: 'records',
    label: 'Fiches contrôlables',
    value: '14 sur 17',
    detail: '3 exceptions synthétiques restent ouvertes',
    tone: 'warning',
  },
  {
    id: 'snapshot',
    label: 'Instantané figé',
    value: 'Non créé',
    detail: 'La génération exigerait une revue autorisée sur le web',
    tone: 'neutral',
  },
  {
    id: 'submission',
    label: 'Dépôt / acceptation',
    value: 'Aucun statut',
    detail: 'Le prototype ne contacte aucun portail gouvernemental',
    tone: 'neutral',
  },
] as const;

export function getOperationalAction(id: string | undefined): OperationalAction | undefined {
  return id ? operationalActions.find((action) => action.id === id) : undefined;
}

