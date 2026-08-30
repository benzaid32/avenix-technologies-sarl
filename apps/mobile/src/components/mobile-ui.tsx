import type { PropsWithChildren, ReactNode } from 'react';
import { Link } from 'expo-router';
import {
  I18nManager,
  Pressable,
  ScrollView,
  StyleSheet,
  Text,
  View,
} from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import { copy } from '@/i18n';
import { colors, radii, spacing, touchTarget, typography } from '@/theme/tokens';
import type {
  ActionStatus,
  DefinitionRowData,
  OperationalAction,
  PulseItem,
  SemanticTone,
} from '@/types/operations';

interface AppScreenProps extends PropsWithChildren {
  readonly eyebrow: string;
  readonly title: string;
  readonly afterTitle?: ReactNode;
  readonly showPrototypeNotice?: boolean;
}

export function AppScreen({
  eyebrow,
  title,
  afterTitle,
  showPrototypeNotice = true,
  children,
}: AppScreenProps) {
  return (
    <SafeAreaView style={styles.safeArea}>
      <ScrollView
        alwaysBounceVertical={false}
        contentContainerStyle={styles.screenContent}
        showsVerticalScrollIndicator={false}
      >
        <View style={styles.header}>
          <Text style={styles.eyebrow}>{eyebrow}</Text>
          <Text accessibilityRole="header" style={styles.pageTitle}>
            {title}
          </Text>
          {afterTitle}
        </View>
        {showPrototypeNotice ? <PrototypeNotice /> : null}
        {children}
      </ScrollView>
    </SafeAreaView>
  );
}

export function PrototypeNotice() {
  return (
    <View accessibilityRole="summary" style={styles.prototypeNotice}>
      <View accessibilityElementsHidden style={styles.prototypeMarker} />
      <Text style={styles.prototypeText}>{copy.common.demoNotice}</Text>
    </View>
  );
}

interface SectionHeadingProps {
  readonly title: string;
  readonly description?: string;
}

export function SectionHeading({ title, description }: SectionHeadingProps) {
  return (
    <View style={styles.sectionHeading}>
      <Text accessibilityRole="header" style={styles.sectionTitle}>
        {title}
      </Text>
      {description ? <Text style={styles.sectionDescription}>{description}</Text> : null}
    </View>
  );
}

const toneStyles = {
  neutral: { backgroundColor: colors.surfaceMuted, color: colors.inkMuted },
  info: { backgroundColor: colors.infoSurface, color: colors.infoText },
  success: { backgroundColor: colors.successSurface, color: colors.successText },
  warning: { backgroundColor: colors.warningSurface, color: colors.warningText },
  danger: { backgroundColor: colors.dangerSurface, color: colors.dangerText },
} satisfies Record<SemanticTone, { backgroundColor: string; color: string }>;

interface StatusLabelProps {
  readonly label: string;
  readonly tone: SemanticTone;
}

export function StatusLabel({ label, tone }: StatusLabelProps) {
  const semanticStyle = toneStyles[tone];

  return (
    <View style={[styles.statusLabel, { backgroundColor: semanticStyle.backgroundColor }]}>
      <Text style={[styles.statusLabelText, { color: semanticStyle.color }]}>{label}</Text>
    </View>
  );
}

interface OperationalPulseProps {
  readonly items: readonly PulseItem[];
}

export function OperationalPulse({ items }: OperationalPulseProps) {
  return (
    <View accessibilityLabel="État opérationnel de démonstration" style={styles.pulse}>
      <View style={styles.connectionRow}>
        <View style={styles.connectionCopy}>
          <Text style={styles.property}>{copy.common.demoProperty}</Text>
          <Text style={styles.saveState}>
            {copy.common.online} · {copy.common.lastConfirmed}
          </Text>
        </View>
        <StatusLabel label="Synthétique" tone="info" />
      </View>
      <View style={styles.metrics}>
        {items.map((item, index) => (
          <View
            key={item.id}
            style={[styles.metricRow, index < items.length - 1 ? styles.divider : null]}
          >
            <Text style={styles.metricLabel}>{item.label}</Text>
            <StatusLabel label={item.value} tone={item.tone} />
          </View>
        ))}
      </View>
    </View>
  );
}

const toneByActionStatus = {
  ready: 'success',
  attention: 'warning',
  blocked: 'danger',
} satisfies Record<ActionStatus, SemanticTone>;

interface ActionRowProps {
  readonly action: OperationalAction;
  readonly showDivider: boolean;
}

export function ActionRow({ action, showDivider }: ActionRowProps) {
  return (
    <Link href={{ pathname: '/action/[id]', params: { id: action.id } }} asChild>
      <Pressable
        accessibilityHint="Ouvre les détails synthétiques de cette action"
        accessibilityLabel={`${action.title}. ${action.statusLabel}. ${action.dueLabel}`}
        accessibilityRole="button"
        style={({ pressed }) => [
          styles.actionRow,
          showDivider ? styles.divider : null,
          pressed ? styles.rowPressed : null,
        ]}
      >
        <View style={styles.actionCopy}>
          <View style={styles.metaRow}>
            <StatusLabel label={action.statusLabel} tone={toneByActionStatus[action.status]} />
            <Text style={styles.due}>{action.dueLabel}</Text>
          </View>
          <Text style={styles.actionTitle}>{action.title}</Text>
          <Text style={styles.actionSummary}>{action.summary}</Text>
        </View>
        <Text accessibilityElementsHidden style={styles.chevron}>
          {I18nManager.isRTL ? '‹' : '›'}
        </Text>
      </Pressable>
    </Link>
  );
}

interface DefinitionRowProps {
  readonly row: DefinitionRowData;
  readonly showDivider: boolean;
}

export function DefinitionRow({ row, showDivider }: DefinitionRowProps) {
  return (
    <View style={[styles.definitionRow, showDivider ? styles.divider : null]}>
      <View style={styles.definitionCopy}>
        <Text style={styles.definitionLabel}>{row.label}</Text>
        {row.detail ? <Text style={styles.definitionDetail}>{row.detail}</Text> : null}
      </View>
      <StatusLabel label={row.value} tone={row.tone ?? 'neutral'} />
    </View>
  );
}

interface InfoPanelProps {
  readonly title: string;
  readonly body: string;
  readonly tone?: Extract<SemanticTone, 'neutral' | 'info' | 'warning'>;
}

const panelTones = {
  neutral: { backgroundColor: colors.surface, borderColor: colors.borderStrong },
  info: { backgroundColor: colors.infoSurface, borderColor: colors.infoText },
  warning: { backgroundColor: colors.warningSurface, borderColor: colors.warningText },
} as const;

export function InfoPanel({ title, body, tone = 'neutral' }: InfoPanelProps) {
  const semanticStyle = panelTones[tone];

  return (
    <View
      style={[
        styles.infoPanel,
        { backgroundColor: semanticStyle.backgroundColor, borderColor: semanticStyle.borderColor },
      ]}
    >
      <Text accessibilityRole="header" style={styles.infoTitle}>
        {title}
      </Text>
      <Text style={styles.infoBody}>{body}</Text>
    </View>
  );
}

interface PrimaryButtonProps {
  readonly label: string;
  readonly onPress: () => void;
}

export function PrimaryButton({ label, onPress }: PrimaryButtonProps) {
  return (
    <Pressable
      accessibilityRole="button"
      onPress={onPress}
      style={({ pressed }) => [styles.button, pressed ? styles.buttonPressed : null]}
    >
      <Text style={styles.buttonLabel}>{label}</Text>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  safeArea: { flex: 1, backgroundColor: colors.canvas },
  screenContent: {
    paddingHorizontal: spacing.md,
    paddingTop: spacing.md,
    paddingBottom: spacing.xxl,
  },
  header: { marginBottom: spacing.md },
  eyebrow: {
    color: colors.accent,
    fontFamily: typography.family,
    fontSize: typography.size.caption,
    fontWeight: typography.weight.semibold,
    letterSpacing: 0.8,
    lineHeight: 16,
    marginBottom: spacing.xs,
    textTransform: 'uppercase',
    textAlign: 'auto',
  },
  pageTitle: {
    color: colors.ink,
    fontFamily: typography.family,
    fontSize: typography.size.title,
    fontWeight: typography.weight.semibold,
    letterSpacing: -0.4,
    lineHeight: 34,
    textAlign: 'auto',
  },
  prototypeNotice: {
    alignItems: 'center',
    alignSelf: 'flex-start',
    backgroundColor: colors.infoSurface,
    borderRadius: radii.small,
    flexDirection: 'row',
    marginBottom: spacing.lg,
    paddingHorizontal: spacing.sm,
    paddingVertical: spacing.xs,
  },
  prototypeMarker: {
    backgroundColor: colors.infoText,
    borderRadius: 4,
    height: 8,
    marginEnd: spacing.xs,
    width: 8,
  },
  prototypeText: {
    color: colors.infoText,
    fontFamily: typography.family,
    fontSize: typography.size.caption,
    fontWeight: typography.weight.medium,
    letterSpacing: 0.15,
    lineHeight: 16,
    textAlign: 'auto',
  },
  sectionHeading: { marginBottom: spacing.sm },
  sectionTitle: {
    color: colors.ink,
    fontFamily: typography.family,
    fontSize: typography.size.lead,
    fontWeight: typography.weight.semibold,
    lineHeight: 24,
    textAlign: 'auto',
  },
  sectionDescription: {
    color: colors.inkMuted,
    fontFamily: typography.family,
    fontSize: typography.size.small,
    lineHeight: 20,
    marginTop: spacing.xxs,
    textAlign: 'auto',
  },
  statusLabel: {
    alignSelf: 'flex-start',
    borderRadius: radii.status,
    paddingHorizontal: spacing.xs,
    paddingVertical: spacing.xxs,
  },
  statusLabelText: {
    fontFamily: typography.family,
    fontSize: typography.size.caption,
    fontWeight: typography.weight.semibold,
    letterSpacing: 0.15,
    lineHeight: 16,
    textAlign: 'auto',
  },
  pulse: {
    backgroundColor: colors.surface,
    borderColor: colors.borderStrong,
    borderRadius: radii.medium,
    borderWidth: 1,
    marginBottom: spacing.xl,
  },
  connectionRow: {
    alignItems: 'flex-start',
    flexDirection: 'row',
    justifyContent: 'space-between',
    padding: spacing.md,
  },
  connectionCopy: { flex: 1, marginEnd: spacing.sm, minWidth: 0 },
  property: {
    color: colors.ink,
    fontFamily: typography.family,
    fontSize: typography.size.body,
    fontWeight: typography.weight.semibold,
    lineHeight: 22,
    textAlign: 'auto',
  },
  saveState: {
    color: colors.inkMuted,
    fontFamily: typography.family,
    fontSize: typography.size.caption,
    letterSpacing: 0.15,
    lineHeight: 17,
    marginTop: spacing.xxs,
    textAlign: 'auto',
  },
  metrics: { borderTopColor: colors.border, borderTopWidth: 1 },
  metricRow: {
    alignItems: 'center',
    flexDirection: 'row',
    justifyContent: 'space-between',
    minHeight: 52,
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.xs,
  },
  metricLabel: {
    color: colors.ink,
    flex: 1,
    fontFamily: typography.family,
    fontSize: typography.size.small,
    fontWeight: typography.weight.medium,
    lineHeight: 20,
    marginEnd: spacing.sm,
    textAlign: 'auto',
  },
  divider: { borderBottomColor: colors.border, borderBottomWidth: 1 },
  actionRow: {
    alignItems: 'center',
    flexDirection: 'row',
    minHeight: touchTarget.minimum,
    paddingVertical: spacing.md,
  },
  rowPressed: { backgroundColor: colors.accentTint },
  actionCopy: { flex: 1, minWidth: 0, paddingEnd: spacing.sm },
  metaRow: {
    alignItems: 'center',
    flexDirection: 'row',
    flexWrap: 'wrap',
    gap: spacing.xs,
    marginBottom: spacing.xs,
  },
  due: {
    color: colors.inkSubtle,
    fontFamily: typography.family,
    fontSize: typography.size.caption,
    fontWeight: typography.weight.medium,
    letterSpacing: 0.15,
    lineHeight: 16,
    textAlign: 'auto',
  },
  actionTitle: {
    color: colors.ink,
    fontFamily: typography.family,
    fontSize: typography.size.body,
    fontWeight: typography.weight.semibold,
    lineHeight: 22,
    textAlign: 'auto',
  },
  actionSummary: {
    color: colors.inkMuted,
    fontFamily: typography.family,
    fontSize: typography.size.small,
    lineHeight: 20,
    marginTop: spacing.xxs,
    textAlign: 'auto',
  },
  chevron: {
    color: colors.accent,
    fontFamily: typography.family,
    fontSize: 28,
    lineHeight: 32,
    minWidth: touchTarget.minimum,
    textAlign: 'center',
  },
  definitionRow: {
    alignItems: 'flex-start',
    flexDirection: 'row',
    minHeight: 64,
    paddingVertical: spacing.sm,
  },
  definitionCopy: { flex: 1, marginEnd: spacing.sm, minWidth: 0 },
  definitionLabel: {
    color: colors.ink,
    fontFamily: typography.family,
    fontSize: typography.size.body,
    fontWeight: typography.weight.medium,
    lineHeight: 22,
    textAlign: 'auto',
  },
  definitionDetail: {
    color: colors.inkMuted,
    fontFamily: typography.family,
    fontSize: typography.size.small,
    lineHeight: 20,
    marginTop: spacing.xxs,
    textAlign: 'auto',
  },
  infoPanel: { borderRadius: radii.small, borderWidth: 1, padding: spacing.md },
  infoTitle: {
    color: colors.ink,
    fontFamily: typography.family,
    fontSize: typography.size.body,
    fontWeight: typography.weight.semibold,
    lineHeight: 22,
    textAlign: 'auto',
  },
  infoBody: {
    color: colors.inkMuted,
    fontFamily: typography.family,
    fontSize: typography.size.small,
    lineHeight: 21,
    marginTop: spacing.xs,
    textAlign: 'auto',
  },
  button: {
    alignItems: 'center',
    alignSelf: 'flex-start',
    backgroundColor: colors.accent,
    borderRadius: radii.small,
    justifyContent: 'center',
    marginTop: spacing.lg,
    minHeight: touchTarget.minimum,
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.sm,
  },
  buttonPressed: { backgroundColor: colors.accentPressed },
  buttonLabel: {
    color: colors.onAccent,
    fontFamily: typography.family,
    fontSize: typography.size.small,
    fontWeight: typography.weight.semibold,
    letterSpacing: 0.15,
    lineHeight: 20,
    textAlign: 'center',
  },
});

