import { StyleSheet, Text, View } from "react-native";

import type { RidePoint, RoutePlan } from "../lib/rides-api";
import { colors, radius, spacing, typography } from "../theme/tokens";

// Android has the interactive renderer. Web and iOS show the same saved
// waypoints as a clear route overview without implying road geometry.
export function RideMap({ plan }: { plan: RoutePlan; onPick?: (point: RidePoint) => void }) {
  const stops = [
    ...plan.breakpoints.map((point, index) => ({ label: `Breakpoint ${index + 1}`, point })),
    ...(plan.destination ? [{ label: "Destination", point: plan.destination }] : []),
  ];
  if (stops.length === 0) return <View style={styles.empty}>
    <View style={styles.emptyMark}><Text style={styles.emptyMarkText}>◎</Text></View>
    <Text style={styles.heading}>No waypoints yet</Text>
    <Text style={styles.caption}>Add a destination or breakpoint to give this ride a route.</Text>
  </View>;
  return <View style={styles.overview}>
    <Text style={styles.heading}>Saved waypoints</Text>
    {stops.map(({ label, point }, index) => <View key={label} style={styles.stop}>
      <View style={styles.rail}>
        <View style={styles.dot} />
        {index < stops.length - 1 ? <View style={styles.line} /> : null}
      </View>
      <View style={styles.stopCopy}>
        <Text style={styles.stopLabel}>{label}</Text>
        <Text style={[styles.caption, styles.stopCoordinate]}>{point.latitude}, {point.longitude}</Text>
      </View>
    </View>)}
  </View>;
}

const styles = StyleSheet.create({
  overview: { padding: spacing.lg, borderRadius: radius.xl, backgroundColor: colors.surfaceMuted, gap: spacing.md },
  empty: { padding: spacing.xl, borderRadius: radius.xl, backgroundColor: colors.surfaceMuted, alignItems: "center", gap: spacing.sm },
  emptyMark: { width: 48, height: 48, borderRadius: radius.pill, backgroundColor: colors.accentSoft, alignItems: "center", justifyContent: "center" },
  emptyMarkText: { fontSize: 28, lineHeight: 34, color: colors.brand },
  heading: { ...typography.heading3, color: colors.text },
  caption: { ...typography.bodySmall, color: colors.textMuted, textAlign: "center" },
  stop: { flexDirection: "row", alignItems: "stretch", gap: spacing.md },
  rail: { width: 16, alignItems: "center" },
  dot: { width: 12, height: 12, borderRadius: radius.pill, backgroundColor: colors.brand },
  line: { width: 2, flex: 1, minHeight: 26, backgroundColor: colors.border },
  stopCopy: { flex: 1, paddingBottom: spacing.md, gap: spacing.xs },
  stopLabel: { ...typography.bodySmall, fontFamily: "Inter_700Bold", color: colors.text },
  stopCoordinate: { textAlign: "left" },
});
