import { StyleSheet, Text, View } from 'react-native';

import {
  AppScreen,
  DefinitionRow,
  InfoPanel,
  SectionHeading,
} from '@/components/mobile-ui';
import { complianceRows, movementRows } from '@/data/synthetic-operations';
import { copy } from '@/i18n';
import { colors, spacing, typography } from '@/theme/tokens';

export default function OperationsScreen() {
  return (
    <AppScreen eyebrow={copy.operations.eyebrow} title={copy.operations.title}>
      <View style={styles.section}>
        <SectionHeading title={copy.operations.dayHeading} />
        {movementRows.map((row, index) => (
          <DefinitionRow
            key={row.id}
            row={row}
            showDivider={index < movementRows.length - 1}
          />
        ))}
      </View>

      <View style={styles.section}>
        <SectionHeading title={copy.operations.complianceHeading} />
        {complianceRows.map((row, index) => (
          <DefinitionRow
            key={row.id}
            row={row}
            showDivider={index < complianceRows.length - 1}
          />
        ))}
        <Text style={styles.qualifier}>{copy.operations.complianceNote}</Text>
      </View>

      <InfoPanel
        title="Aucun portail connecté"
        body="Le scaffold ne possède aucun identifiant gouvernemental et ne génère, ne dépose ou ne soumet aucun fichier."
        tone="info"
      />
    </AppScreen>
  );
}

const styles = StyleSheet.create({
  section: { marginBottom: spacing.xl },
  qualifier: {
    color: colors.inkMuted,
    fontFamily: typography.family,
    fontSize: typography.size.caption,
    letterSpacing: 0.15,
    lineHeight: 18,
    marginTop: spacing.sm,
    textAlign: 'auto',
  },
});

