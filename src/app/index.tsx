import { useState } from "react";
import { KeyboardAvoidingView, Platform, Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { StatusBar } from "expo-status-bar";
import { Image } from "expo-image";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { sceneArt } from "../components/Artwork";
import { BrandMark } from "../components/BrandMark";
import { Button } from "../components/Button";
import { Entrance } from "../components/Entrance";
import { IconButton } from "../components/IconButton";
import { OtpField } from "../components/OtpField";
import { StateNotice } from "../components/StateNotice";
import { TextField } from "../components/TextField";
import { useAccountAuth } from "../lib/account-auth";
import { allowLocalDevHttp, apiBaseUrl } from "../lib/api-base-url";
import { colors, fonts, radius, spacing, typography } from "../theme/tokens";

type Mode = "register" | "login" | "recover";
const unavailableMessage = () => process.env.NODE_ENV === "development"
  ? "Start the local API, set EXPO_PUBLIC_GROUPIFY_API_URL, then restart Expo. See the Windows local setup guide."
  : "Please try again later.";

export default function Index() {
  const insets = useSafeAreaInsets();
  const { register, login, verify, startRecovery, confirmRecovery } = useAccountAuth();
  const [welcome, setWelcome] = useState(true);
  const [mode, setMode] = useState<Mode>("register");
  const [step, setStep] = useState<"credentials" | "otp">("credentials");
  const [username, setUsername] = useState("");
  const [displayName, setDisplayName] = useState("");
  const [password, setPassword] = useState("");
  const [otp, setOtp] = useState("");
  const [challengeId, setChallengeId] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const apiConfigured = apiBaseUrl(process.env.EXPO_PUBLIC_GROUPIFY_API_URL, allowLocalDevHttp(Platform.OS)) !== null;
  function switchMode(next: Mode) { setMode(next); setStep("credentials"); setOtp(""); setChallengeId(""); setError(""); setNotice(""); }
  function begin(next: Mode) { switchMode(next); setWelcome(false); }
  async function submit() {
    if (busy) return;
    setBusy(true); setError("");
    try {
      const challenge = mode === "register" ? await register(username.trim(), displayName.trim(), password)
        : mode === "recover" ? await startRecovery(username.trim(), password) : await login(username.trim(), password);
      setPassword(""); setChallengeId(challenge); setOtp(""); setStep("otp");
    } catch (cause) { setError(cause instanceof Error ? cause.message : "Sign-in failed. Please try again."); }
    finally { setBusy(false); }
  }
  async function submitOtp() {
    if (busy || otp.length !== 6) return;
    setBusy(true); setError("");
    try {
      if (mode === "recover") {
        await confirmRecovery(challengeId, otp);
        setMode("login"); setStep("credentials"); setOtp(""); setChallengeId("");
        setNotice("Account restored. Sign in with your password and a new test code.");
      } else await verify(challengeId, otp);
    }
    catch (cause) { setError(cause instanceof Error ? cause.message : "Could not verify code. Please try again."); }
    finally { setBusy(false); }
  }

  if (welcome) return <View style={styles.welcome}>
    <StatusBar style="dark" />
    <Image source={sceneArt} contentFit="cover" accessible={false} style={styles.scene} />
    <ScrollView contentContainerStyle={[styles.welcomeContent, { paddingBottom: Math.max(insets.bottom, spacing.lg) + spacing.lg }]}>
      <Entrance style={styles.welcomeCopy}>
        <Text accessibilityRole="header" style={styles.welcomeTitle}>Ride. Explore.{"\n"}Belong.</Text>
        <Text style={styles.welcomeBody}>Join riding communities, plan group rides, navigate together, stay connected, and ride safer — all in one app.</Text>
      </Entrance>
      <Entrance delay={120} style={styles.welcomeActions}>
        {!apiConfigured ? <StateNotice kind="error" title="Sign-in is unavailable" message={unavailableMessage()} /> : <>
          <Button label="Get Started" trailingIcon="forward" onPress={() => begin("register")} />
          <Pressable accessibilityRole="button" accessibilityLabel="Already have an account? Log in" onPress={() => begin("login")} style={styles.link}>
            <Text style={styles.welcomeLinkText}>Already have an account? <Text style={styles.welcomeLinkAction}>Log in</Text></Text>
          </Pressable>
        </>}
      </Entrance>
    </ScrollView>
  </View>;

  const title = step === "otp" ? mode === "recover" ? "Confirm recovery" : "Verify your account"
    : mode === "register" ? "Create your account" : mode === "recover" ? "Recover your account" : "Welcome back";
  const subtitle = step === "otp" ? `Enter the 6-digit test code for ${username.trim().toLowerCase()}.`
    : mode === "register" ? "Join your riding community in a minute." : mode === "recover"
      ? "Enter your username and password to recover within 30 days of deactivation. Your data has been retained."
      : "Log in to see your groups and rides.";

  return <KeyboardAvoidingView behavior={Platform.OS === "ios" ? "padding" : undefined} style={styles.screen}>
    <StatusBar style="dark" />
    <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={[styles.content,
      { paddingTop: insets.top + spacing.sm, paddingBottom: Math.max(insets.bottom, spacing.xl) + spacing.lg }]}>
      <IconButton icon="back" label={step === "otp" ? `Back to ${mode === "register" ? "sign up" : "log in"}` : "Back to welcome"}
        onPress={() => { if (step === "otp") { setStep("credentials"); setOtp(""); setError(""); } else setWelcome(true); }} style={styles.back} />
      <Entrance style={styles.brand}><BrandMark size={44} showName /></Entrance>
      <Entrance delay={80} style={styles.heading}>
        <Text accessibilityRole="header" style={styles.title}>{title}</Text>
        <Text style={styles.subtitle}>{subtitle}</Text>
      </Entrance>
      {!apiConfigured ? <StateNotice kind="error" title="Sign-in is unavailable" message={unavailableMessage()} /> : step === "credentials" ? <Entrance delay={140} style={styles.fields}>
        {notice ? <StateNotice kind="info" title="Account restored" message={notice} /> : null}
        {mode === "register" ? <TextField label="Name" value={displayName} onChangeText={setDisplayName} autoComplete="name" editable={!busy} placeholder="Your name" /> : null}
        <TextField label="Username" value={username} onChangeText={setUsername} autoCapitalize="none" autoCorrect={false} autoComplete="username" editable={!busy} placeholder="At least 3 characters" />
        <TextField label="Password" value={password} onChangeText={setPassword} secureTextEntry autoComplete={mode === "register" ? "new-password" : "current-password"} editable={!busy} placeholder="At least 10 characters" />
        {error ? <Text accessibilityRole="alert" style={styles.error}>{error}</Text> : null}
        <Button label={mode === "register" ? "Create account" : mode === "recover" ? "Continue recovery" : "Log in"} loadingLabel="Please wait…" loading={busy} onPress={() => void submit()} />
        <Pressable accessibilityRole="button" onPress={() => switchMode(mode === "register" ? "login" : mode === "recover" ? "login" : "register")} style={styles.link}>
          <Text style={styles.linkText}>{mode === "register" ? "Already have an account? Log in" : mode === "recover" ? "Back to log in" : "New to Groupify? Create an account"}</Text>
        </Pressable>
        {process.env.EXPO_PUBLIC_GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED === "true" && mode === "login" ? <Pressable accessibilityRole="button" onPress={() => switchMode("recover")} style={styles.link}>
          <Text style={styles.linkText}>Recover a deactivated account</Text>
        </Pressable> : null}
      </Entrance> : <Entrance style={styles.sheet}>
        <OtpField label="One-time code" value={otp} onChangeText={setOtp} editable={!busy} />
        {error ? <Text accessibilityRole="alert" style={styles.error}>{error}</Text> : null}
        <Button label={mode === "recover" ? "Restore account" : "Verify and continue"} loadingLabel="Verifying…" loading={busy} disabled={otp.length !== 6} onPress={() => void submitOtp()} />
      </Entrance>}
    </ScrollView>
  </KeyboardAvoidingView>;
}

const styles = StyleSheet.create({
  welcome: { flex: 1, backgroundColor: colors.ink },
  scene: { position: "absolute", top: 0, left: 0, right: 0, aspectRatio: 1170 / 1420 },
  welcomeContent: { flexGrow: 1, justifyContent: "flex-end", width: "100%", maxWidth: 520, alignSelf: "center", paddingHorizontal: spacing.xl, paddingTop: 280, gap: spacing.xl },
  welcomeCopy: { gap: spacing.lg },
  welcomeTitle: { fontFamily: fonts.extraBold, fontSize: 40, lineHeight: 46, color: colors.onInk },
  welcomeBody: { fontFamily: fonts.regular, fontSize: 16, lineHeight: 25, color: colors.onInkMuted },
  welcomeActions: { gap: spacing.sm },
  welcomeLinkText: { fontFamily: fonts.regular, fontSize: 15, lineHeight: 22, color: colors.onInkMuted, textAlign: "center" },
  welcomeLinkAction: { fontFamily: fonts.bold, color: colors.brandOnInk },
  screen: { flex: 1, backgroundColor: colors.background },
  content: { flexGrow: 1, width: "100%", maxWidth: 480, alignSelf: "center", paddingHorizontal: spacing.xl, gap: spacing.xl },
  back: { marginLeft: -spacing.md },
  brand: { alignItems: "center" },
  heading: { gap: spacing.sm },
  title: { ...typography.heading1, fontSize: 28, lineHeight: 36, color: colors.text },
  subtitle: { ...typography.body, color: colors.textMuted },
  fields: { gap: spacing.lg },
  sheet: { gap: spacing.xl, padding: spacing.xl, borderRadius: radius.xxl, backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border,
    shadowColor: colors.ink, shadowOpacity: 0.08, shadowRadius: 24, shadowOffset: { width: 0, height: -4 }, elevation: 4 },
  error: { ...typography.bodySmall, fontFamily: fonts.medium, color: colors.dangerText },
  link: { minHeight: 48, alignItems: "center", justifyContent: "center" },
  linkText: { ...typography.bodySmall, fontFamily: fonts.semiBold, color: colors.brand },
});
