import { SymbolView } from "expo-symbols";
import type { ComponentProps } from "react";
import type { ColorValue, StyleProp, ViewStyle } from "react-native";

import { colors, iconSize } from "../theme/tokens";

type SymbolName = ComponentProps<typeof SymbolView>["name"];

/**
 * One line-icon vocabulary for the whole app: SF Symbols on iOS, Material Symbols on Android and web.
 * Icons are decorative; the control that contains an icon always carries the accessible name.
 */
const symbols = {
  home: { ios: "house", android: "home", web: "home" },
  groups: { ios: "person.2", android: "group", web: "group" },
  rides: { ios: "point.topleft.down.to.point.bottomright.curvepath", android: "route", web: "route" },
  profile: { ios: "person", android: "person", web: "person" },
  search: { ios: "magnifyingglass", android: "search", web: "search" },
  add: { ios: "plus", android: "add", web: "add" },
  chevronRight: { ios: "chevron.right", android: "chevron_right", web: "chevron_right" },
  back: { ios: "arrow.left", android: "arrow_back", web: "arrow_back" },
  forward: { ios: "arrow.right", android: "arrow_forward", web: "arrow_forward" },
  mic: { ios: "mic.fill", android: "mic", web: "mic" },
  warning: { ios: "exclamationmark.triangle", android: "warning", web: "warning" },
  settings: { ios: "gearshape", android: "settings", web: "settings" },
  help: { ios: "questionmark.circle", android: "help", web: "help" },
  motorcycle: { ios: "motorcycle", android: "two_wheeler", web: "two_wheeler" },
  bicycle: { ios: "bicycle", android: "pedal_bike", web: "pedal_bike" },
  calendar: { ios: "calendar", android: "calendar_today", web: "calendar_today" },
  pin: { ios: "mappin.and.ellipse", android: "location_on", web: "location_on" },
  announcement: { ios: "megaphone", android: "campaign", web: "campaign" },
  check: { ios: "checkmark", android: "check", web: "check" },
  checkCircle: { ios: "checkmark.circle.fill", android: "check_circle", web: "check_circle" },
  close: { ios: "xmark", android: "close", web: "close" },
  signOut: { ios: "rectangle.portrait.and.arrow.right", android: "logout", web: "logout" },
  camera: { ios: "camera", android: "photo_camera", web: "photo_camera" },
  location: { ios: "location.fill", android: "near_me", web: "near_me" },
  clock: { ios: "clock", android: "schedule", web: "schedule" },
  refresh: { ios: "arrow.clockwise", android: "refresh", web: "refresh" },
  edit: { ios: "pencil", android: "edit", web: "edit" },
  history: { ios: "clock", android: "history", web: "history" },
  community: { ios: "person.3", android: "groups", web: "groups" },
  lock: { ios: "lock.fill", android: "lock", web: "lock" },
} satisfies Record<string, Exclude<SymbolName, string>>;

export type IconName = keyof typeof symbols;

export function Icon({ name, size = iconSize.md, color = colors.text, style }:
  { name: IconName; size?: number; color?: ColorValue; style?: StyleProp<ViewStyle> }) {
  return <SymbolView name={symbols[name]} size={size} tintColor={color} accessible={false}
    importantForAccessibility="no-hide-descendants" style={style} />;
}
