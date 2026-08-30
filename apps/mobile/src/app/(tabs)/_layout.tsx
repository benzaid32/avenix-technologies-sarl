import { Tabs } from 'expo-router';

import { copy } from '@/i18n';
import { colors, typography } from '@/theme/tokens';

export default function TabsLayout() {
  return (
    <Tabs
      screenOptions={{
        headerShown: false,
        sceneStyle: { backgroundColor: colors.canvas },
        tabBarActiveTintColor: colors.accent,
        tabBarInactiveTintColor: colors.inkMuted,
        tabBarLabelStyle: {
          fontFamily: typography.family,
          fontSize: typography.size.caption,
          fontWeight: typography.weight.semibold,
          letterSpacing: 0.15,
        },
        tabBarStyle: {
          backgroundColor: colors.surface,
          borderTopColor: colors.border,
          borderTopWidth: 1,
          minHeight: 64,
          paddingBottom: 8,
          paddingTop: 8,
        },
      }}
    >
      <Tabs.Screen name="index" options={{ title: copy.navigation.today }} />
      <Tabs.Screen name="operations" options={{ title: copy.navigation.operations }} />
      <Tabs.Screen name="settings" options={{ title: copy.navigation.settings }} />
    </Tabs>
  );
}

