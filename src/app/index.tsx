import { useState } from "react";
import { KeyboardAvoidingView, Platform, Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { StatusBar } from "expo-status-bar";
import { Image } from "expo-image";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { BrandMark } from "../components/BrandMark";
import { Button } from "../components/Button";
import { Entrance } from "../components/Entrance";
import { StateNotice } from "../components/StateNotice";
import { TextField } from "../components/TextField";
import { useAccountAuth } from "../lib/account-auth";
import { allowLocalWebHttp, apiBaseUrl } from "../lib/api-base-url";
import { colors, radius, spacing, typography } from "../theme/tokens";

type Mode = "register" | "login" | "recover";
export default function Index() {
  const insets = useSafeAreaInsets();
  const { register, login, verify, startRecovery, confirmRecovery } = useAccountAuth();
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
  const apiConfigured = apiBaseUrl(process.env.EXPO_PUBLIC_GROUPIFY_API_URL, allowLocalWebHttp(Platform.OS)) !== null;
  function switchMode(next: Mode) { setMode(next); setStep("credentials"); setOtp(""); setChallengeId(""); setError(""); setNotice(""); }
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
  return <KeyboardAvoidingView behavior={Platform.OS === "ios" ? "padding" : undefined} style={styles.screen}>
    <StatusBar style="dark" />
    <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={[styles.content,
      { paddingTop: Math.max(insets.top, 24) + 24, paddingBottom: Math.max(insets.bottom, 24) }]}>
      <Entrance><BrandMark size={40} showName /></Entrance>
      {step === "credentials" ? <Entrance delay={90} style={styles.hero}>
        <Image source={require("../../assets/images/ride-panorama.png")} contentFit="cover" accessible={false} style={styles.heroImage} />
        <Text style={styles.heroCaption}>BETTER RIDES, TOGETHER</Text>
      </Entrance> : null}
      <Entrance delay={140}>
        <Text style={styles.eyebrow}>{step === "otp" ? "ONE MORE STEP" : mode === "register" ? "JOIN THE RIDE" : mode === "recover" ? "RESTORE ACCESS" : "WELCOME BACK"}</Text>
        <Text accessibilityRole="header" style={styles.title}>{step === "otp" ? mode === "recover" ? "Confirm recovery" : "Verify your account" : mode === "register" ? "Create your account" : mode === "recover" ? "Recover your account" : "Welcome back"}</Text>
      </Entrance>
      {!apiConfigured ? <StateNotice kind="error" title="Sign-in is unavailable"
        message={process.env.NODE_ENV === "development"
          ? "Start the local API, set EXPO_PUBLIC_GROUPIFY_API_URL, then restart Expo. See the Windows local setup guide."
          : "Please try again later."} /> : step === "credentials" ? <View style={styles.fields}>
        {notice ? <StateNotice kind="info" title="Account restored" message={notice} /> : null}
        {mode === "recover" ? <Text style={styles.subtitle}>Enter your username and password to recover within 30 days of deactivation. Your data has been retained.</Text> : null}
        {mode === "register" ? <TextField label="Name" value={displayName} onChangeText={setDisplayName} autoComplete="name" editable={!busy} placeholder="Your name" /> : null}
        <TextField label="Username" value={username} onChangeText={setUsername} autoCapitalize="none" autoCorrect={false} editable={!busy} placeholder="At least 3 characters" />
        <TextField label="Password" value={password} onChangeText={setPassword} secureTextEntry editable={!busy} placeholder="At least 10 characters" />
        {error ? <Text accessibilityRole="alert" style={styles.error}>{error}</Text> : null}
        <Button label={mode === "register" ? "Create account" : mode === "recover" ? "Continue recovery" : "Log in"} loadingLabel="Please wait…" loading={busy} onPress={() => void submit()} />
        <Pressable accessibilityRole="button" onPress={() => switchMode(mode === "register" ? "login" : mode === "recover" ? "login" : "register")} style={styles.link}>
          <Text style={styles.linkText}>{mode === "register" ? "Already have an account? Log in" : mode === "recover" ? "Back to log in" : "New to Groupify? Create an account"}</Text>
        </Pressable>
        {process.env.EXPO_PUBLIC_GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED === "true" && mode === "login" ? <Pressable accessibilityRole="button" onPress={() => switchMode("recover")} style={styles.link}>
          <Text style={styles.linkText}>Recover a deactivated account</Text>
        </Pressable> : null}
      </View> : <View style={styles.fields}>
        <Text style={styles.subtitle}>Enter the six digit test code for {username.trim().toLowerCase()}.</Text>
        <TextField label="One-time code" value={otp} onChangeText={(value) => setOtp(value.replace(/\D/g, "").slice(0, 6))}
          keyboardType="number-pad" autoComplete="one-time-code" editable={!busy} maxLength={6} placeholder="222222" />
        {error ? <Text accessibilityRole="alert" style={styles.error}>{error}</Text> : null}
        <Button label={mode === "recover" ? "Restore account" : "Verify and continue"} loadingLabel="Verifying…" loading={busy} disabled={otp.length !== 6} onPress={() => void submitOtp()} />
        <Pressable accessibilityRole="button" onPress={() => { setStep("credentials"); setOtp(""); setError(""); }} style={styles.link}>
          <Text style={styles.linkText}>Back to {mode === "register" ? "sign up" : "log in"}</Text>
        </Pressable>
      </View>}
    </ScrollView>
  </KeyboardAvoidingView>;
}
const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { flexGrow: 1, width: "100%", maxWidth: 430, alignSelf: "center", paddingHorizontal: spacing.xl, gap: spacing.lg },
  hero: { height: 156, overflow: "hidden", borderRadius: radius.xxl, backgroundColor: colors.text },
  heroImage: { width: "100%", height: "100%" },
  heroCaption: { ...typography.caption, color: colors.onBrand, backgroundColor: colors.text, borderRadius: radius.pill, overflow: "hidden", position: "absolute", bottom: spacing.md, left: spacing.md, paddingHorizontal: spacing.md, paddingVertical: spacing.sm, letterSpacing: 1 },
  eyebrow: { ...typography.caption, color: colors.brand, letterSpacing: 1.3, marginBottom: spacing.sm },
  title: { ...typography.display, fontSize: 35, lineHeight: 40, color: colors.text },
  fields: { gap: spacing.lg, backgroundColor: colors.surface, borderRadius: radius.xxl, borderWidth: 1, borderColor: colors.border, padding: spacing.xl },
  subtitle: { ...typography.bodySmall, color: colors.textMuted },
  error: { ...typography.bodySmall, color: colors.dangerText },
  link: { minHeight: 48, alignItems: "center", justifyContent: "center" },
  linkText: { ...typography.bodySmall, color: colors.brand, fontFamily: "Inter_600SemiBold" },
});
