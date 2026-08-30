import { StyleSheet, View } from 'react-native';

import {
  AppScreen,
  DefinitionRow,
  InfoPanel,
  SectionHeading,
} from '@/components/mobile-ui';
import { copy } from '@/i18n';
import { spacing } from '@/theme/tokens';
import type { DefinitionRowData } from '@/types/operations';

const securityRows: readonly DefinitionRowData[] = [
  {
    id: 'session',
    label: 'Session',
    value: 'Absente',
    detail: 'Aucun compte ni jeton n’est créé par le prototype',
    tone: 'neutral',
  },
  {
    id: 'mfa',
    label: 'MFA propriétaire',
    value: 'Requis avant pilote',
    detail: 'Le mécanisme et la récupération restent à concevoir et vérifier',
    tone: 'warning',
  },
  {
    id: 'storage',
    label: 'Stockage local',
    value: 'Aucun',
    detail: 'Pas de cache, identité, secret ou donnée hôtelière persistée',
    tone: 'success',
  },
] as const;

const languageRows: readonly DefinitionRowData[] = [
  {
    id: 'language',
    label: 'Langue du scaffold',
    value: 'Français provisoire',
    detail: 'La terminologie doit être validée avec les opérateurs de Ouarzazate',
    tone: 'info',
  },
  {
    id: 'rtl',
    label: 'Arabe et RTL',
    value: 'À valider',
    detail: 'Aucune traduction juridique ou opérationnelle n’est inventée',
    tone: 'warning',
  },
] as const;

export default function SettingsScreen() {
  return (
    <AppScreen eyebrow={copy.settings.eyebrow} title={copy.settings.title}>
      <View style={styles.section}>
        <SectionHeading title={copy.settings.securityHeading} />
        {securityRows.map((row, index) => (
          <DefinitionRow
            key={row.id}
            row={row}
            showDivider={index < securityRows.length - 1}
          />
        ))}
      </View>

      <View style={styles.section}>
        <SectionHeading title={copy.settings.languageHeading} />
        {languageRows.map((row, index) => (
          <DefinitionRow
            key={row.id}
            row={row}
            showDivider={index < languageRows.length - 1}
          />
        ))}
      </View>

      <InfoPanel
        title={copy.settings.boundaryHeading}
        body={copy.settings.boundaryBody}
        tone="warning"
      />
    </AppScreen>
  );
}

const styles = StyleSheet.create({
  section: { marginBottom: spacing.xl },
});

