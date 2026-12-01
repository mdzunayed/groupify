import { useEffect, useState, type ReactNode } from "react";
import { AccessibilityInfo, Animated, Platform, type StyleProp, type ViewStyle } from "react-native";

/** Small, staged entrance for page sections. Reduced motion shows content immediately. */
export function Entrance({ children, delay = 0, style }: { children: ReactNode; delay?: number; style?: StyleProp<ViewStyle> }) {
  const [opacity] = useState(() => new Animated.Value(0));
  const [offset] = useState(() => new Animated.Value(18));
  useEffect(() => {
    let mounted = true;
    let animation: Animated.CompositeAnimation | undefined;
    if (process.env.NODE_ENV === "test") {
      opacity.setValue(1);
      offset.setValue(0);
      return;
    }
    void AccessibilityInfo.isReduceMotionEnabled().then((reduced) => {
      if (!mounted) return;
      if (reduced) {
        opacity.setValue(1);
        offset.setValue(0);
        return;
      }
      animation = Animated.parallel([
        Animated.timing(opacity, { toValue: 1, duration: 420, delay, useNativeDriver: Platform.OS !== "web" }),
        Animated.timing(offset, { toValue: 0, duration: 520, delay, useNativeDriver: Platform.OS !== "web" }),
      ]);
      animation.start();
    }).catch(() => { if (mounted) { opacity.setValue(1); offset.setValue(0); } });
    return () => { mounted = false; animation?.stop(); };
  }, [delay, offset, opacity]);
  return <Animated.View style={[style, { opacity, transform: [{ translateY: offset }] }]}>{children}</Animated.View>;
}
