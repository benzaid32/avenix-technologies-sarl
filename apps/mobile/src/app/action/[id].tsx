import { router, useLocalSearchParams } from 'expo-router';
import { StyleSheet, Text, View } from 'react-native';

import {
  AppScreen,
  InfoPanel,
  PrimaryButton,
  StatusLabel,
} from '@/components/mobile-ui';
import { getOperationalAction } from '@/data/synthetic-operations';
import { copy } from '@/i18n';
import { colors, spacing, typography } from '@/theme/tokens';
import type { ActionStatus, SemanticTone } from '@/types/operations';

const toneByStatus = {
  ready: 'success',
  attention: 'warning',
  blocked: 'danger',
} satisfies Record<ActionStatus, SemanticTone>;

export default function ActionDetailScreen() {
  const { id } = useLocalSearchParams<{ id?: string | string[] }>();
  const normalizedId = Array.isArray(id) ? id[0] : id;
  const action = getOperationalAction(normalizedId);

  if (!action) {
    return (
      <AppScreen eyebrow={copy.action.eyebrow} title={copy.action.unknownTitle}>
        <InfoPanel
          title={copy.action.unknownTitle}
          body={copy.action.unknownBody}
          tone="warning"
        />
        <PrimaryButton label={copy.action.returnToToday} onPress={() => router.replace('/')} />
      </AppScreen>
    );
  }

  return (
    <AppScreen eyebrow={copy.action.eyebrow} title={action.title}>
      <View style={styles.metaRow}>
        <StatusLabel label={action.statusLabel} tone={toneByStatus[action.status]} />
        <Text style={styles.due}>{action.dueLabel}</Text>
      </View>

      <Text style={styles.detail}>{action.detail}</Text>

      <InfoPanel
        title={copy.action.unavailableHeading}
        body={copy.action.unavailableBody}
        tone="info"
      />

      <PrimaryButton label={copy.action.returnToToday} onPress={() => router.replace('/')} />
    </AppScreen>
  );
}

const styles = StyleSheet.create({
  metaRow: {
    alignItems: 'center',
    flexDirection: 'row',
    flexWrap: 'wrap',
    gap: spacing.xs,
    marginBottom: spacing.lg,
  },
  due: {
    color: colors.inkMuted,
    fontFamily: typography.family,
    fontSize: typography.size.small,
    fontWeight: typography.weight.medium,
    lineHeight: 20,
    textAlign: 'auto',
  },
  detail: {
    color: colors.ink,
    fontFamily: typography.family,
    fontSize: typography.size.body,
    lineHeight: 25,
    marginBottom: spacing.lg,
    textAlign: 'auto',
  },
});

