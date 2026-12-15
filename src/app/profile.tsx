import { useAccountAuth } from "../lib/account-auth";
import { fetch as expoFetch } from "expo/fetch";
import * as ImagePicker from "expo-image-picker";
import { useRouter } from "expo-router";
import { StatusBar } from "expo-status-bar";
import { useEffect, useRef, useState } from "react";
import { ActivityIndicator, Image, Platform, Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { Button } from "../components/Button";
import { BottomTabs } from "../components/BottomTabs";
import { Entrance } from "../components/Entrance";
import { StateNotice } from "../components/StateNotice";
import { SignOutButton } from "../components/SignOutButton";
import { StateScreen } from "../components/StateScreen";
import { TextField } from "../components/TextField";
import { allowLocalDevHttp } from "../lib/api-base-url";
import { createProfileApi, ProfileApiError, type ProfileRecord, type RiderType } from "../lib/profile-api";
import { createProfilePhotoApi } from "../lib/profile-photo-api";
import { colors, radius, spacing, typography } from "../theme/tokens";

export default function Profile() {
  const { isLoaded, isSignedIn, userId, sessionId, displayName, getToken } = useAccountAuth();
  const router = useRouter();
  if (!isLoaded || !isSignedIn || !userId || !sessionId) {
    return <StateScreen title="Rider details unavailable" message="Return home and check your sign-in status.">
      <Button label="Back to home" variant="text" onPress={() => router.replace("/home")} />
    </StateScreen>;
  }
  // A different account or session must never inherit another rider's draft or requests.
  return <ProfileEditor key={`${userId}:${sessionId}`} accountName={displayName ?? ""} getToken={getToken} />;
}

function ProfileEditor({ accountName, getToken }: { accountName: string; getToken: () => Promise<string | null> }) {
  const insets = useSafeAreaInsets();
  const { startDeactivation, confirmDeactivation, startDeletion, confirmDeletion } = useAccountAuth();
  const [deactivationPassword, setDeactivationPassword] = useState("");
  const [deactivationCode, setDeactivationCode] = useState("");
  const [deactivationChallenge, setDeactivationChallenge] = useState("");
  const [deactivationBusy, setDeactivationBusy] = useState(false);
  const [deactivationError, setDeactivationError] = useState("");
  const [deletionPassword, setDeletionPassword] = useState("");
  const [deletionCode, setDeletionCode] = useState("");
  const [deletionChallenge, setDeletionChallenge] = useState("");
  const [deletionBusy, setDeletionBusy] = useState(false);
  const [deletionError, setDeletionError] = useState("");
  const [opened, setOpened] = useState(false);
  const [record, setRecord] = useState<ProfileRecord | null>(null);
  const [displayName, setDisplayName] = useState("");
  const [riderType, setRiderType] = useState<RiderType | null>(null);
  const [vehicleDescription, setVehicleDescription] = useState("");
  const [photoUri, setPhotoUri] = useState<string | null>(null);
  const [photoBusy, setPhotoBusy] = useState(false);
  const [busy, setBusy] = useState<"open" | "save" | null>(null);
  const [reloadRequired, setReloadRequired] = useState(false);
  const [blocked, setBlocked] = useState(false);
  const [notice, setNotice] = useState<{ title: string; message: string; error?: boolean } | null>(null);
  const pending = useRef(false);
  const initialLoadAttempted = useRef(false);
  const active = useRef(true);
  const controller = useRef<AbortController | null>(null);
  useEffect(() => {
    active.current = true;
    return () => { active.current = false; controller.current?.abort(); pending.current = false; initialLoadAttempted.current = false; };
  }, []);

  let api: ReturnType<typeof createProfileApi> | null = null;
  let photoApi: ReturnType<typeof createProfilePhotoApi> | null = null;
  try {
    api = createProfileApi({ baseUrl: process.env.EXPO_PUBLIC_GROUPIFY_API_URL, getToken,
      fetcher: expoFetch, allowLocalHttp: allowLocalDevHttp(Platform.OS) });
    photoApi = createProfilePhotoApi({ baseUrl: process.env.EXPO_PUBLIC_GROUPIFY_API_URL, getToken,
      fetcher: expoFetch, allowLocalHttp: allowLocalDevHttp(Platform.OS) });
  } catch { /* The configuration notice below explains the unavailable service. */ }

  function apply(saved: ProfileRecord | null) {
    setRecord(saved);
    setDisplayName(saved?.profile.displayName ?? accountName);
    setRiderType(saved?.profile.riderType ?? null);
    setVehicleDescription(saved?.profile.vehicleDescription ?? "");
    setOpened(true);
    setReloadRequired(false);
  }

  function edited() { if (notice && !notice.error) setNotice(null); }

  async function choosePhoto() {
    if (!photoApi || photoBusy || blocked || !opened || !record) return;
    setPhotoBusy(true); setNotice(null);
    try {
      const selected = await ImagePicker.launchImageLibraryAsync({ mediaTypes: ["images"],
        allowsEditing: true, aspect: [1, 1], quality: 0.7, base64: true, exif: false });
      if (selected.canceled) return;
      const jpeg = selected.assets[0]?.base64;
      if (!jpeg) throw new Error("The selected picture could not be read.");
      const uri = await photoApi.put(jpeg);
      if (active.current) { setPhotoUri(uri); setNotice({ title: "Picture saved", message: "Your profile picture has been updated." }); }
    } catch (error) {
      if (active.current) setNotice({ title: "Picture could not be saved",
        message: error instanceof ProfileApiError && error.kind === "invalid" ? "Choose a JPEG or PNG picture under 3 MB." :
          error instanceof Error ? error.message : "Please try again.", error: true });
    } finally { if (active.current) setPhotoBusy(false); }
  }

  async function removePhoto() {
    if (!photoApi || photoBusy || blocked) return;
    setPhotoBusy(true); setNotice(null);
    try {
      await photoApi.remove();
      if (active.current) { setPhotoUri(null); setNotice({ title: "Picture removed", message: "Your profile picture has been removed." }); }
    } catch {
      if (active.current) setNotice({ title: "Picture could not be removed", message: "Please try again.", error: true });
    } finally { if (active.current) setPhotoBusy(false); }
  }

  async function request(operation: "open" | "save") {
    if (!api || pending.current || blocked || (operation === "save" && reloadRequired)) return;
    if (operation === "save" && (!displayName.trim() || !riderType)) {
      setNotice({ title: "Check your details", message: !displayName.trim() ? "Enter a display name." : "Choose your riding type.", error: true });
      return;
    }
    pending.current = true;
    const abort = new AbortController();
    controller.current = abort;
    setBusy(operation);
    setNotice(null);
    try {
      if (operation === "open") {
        if (!opened) await api.bootstrap(abort.signal);
        const saved = await api.get(abort.signal);
        if (active.current && !abort.signal.aborted) apply(saved);
        if (saved && photoApi) {
          try { const uri = await photoApi.get(); if (active.current && !abort.signal.aborted) setPhotoUri(uri); }
          catch { if (active.current && !abort.signal.aborted) setNotice({ title: "Picture unavailable", message: "Your details loaded, but the picture could not be loaded. Try again later.", error: true }); }
        } else if (active.current && !abort.signal.aborted) setPhotoUri(null);
      } else {
        const input = { displayName, riderType: riderType!, vehicleDescription };
        const saved = record ? await api.update(input, record, abort.signal) : await api.create(input, abort.signal);
        if (active.current && !abort.signal.aborted) {
          apply(saved);
          setNotice({ title: "Details saved", message: "Your text details have been saved." });
        }
      }
    } catch (error) {
      if (!active.current || abort.signal.aborted) return;
      const kind = error instanceof ProfileApiError ? error.kind : "unavailable";
      if (kind === "authentication" || kind === "forbidden") {
        apply(null);
        setOpened(false);
        setBlocked(true);
        setNotice({ title: "Rider details unavailable", message: "Your account cannot access rider details. Return home and check your sign-in status.", error: true });
      } else if (operation === "save" && kind !== "invalid") {
        setReloadRequired(true);
        setNotice({ title: kind === "conflict" ? "Your saved details changed" : "Save could not be confirmed",
          message: "Your text is still here. Reload saved details before saving again. Reload replaces your unsaved text with the latest saved details.", error: true });
      } else {
        setNotice({ title: kind === "invalid" ? "Check your details" : "Could not open rider details",
          message: kind === "invalid" ? "Use a name of up to 80 characters and vehicle details of up to 160 characters, without control characters." : "Please try again when the service is available.", error: true });
      }
    } finally {
      if (active.current && !abort.signal.aborted) { pending.current = false; setBusy(null); }
    }
  }

  useEffect(() => {
    if (!api || initialLoadAttempted.current) return;
    initialLoadAttempted.current = true;
    void request("open");
    // The first load is scoped to this mounted rider session; later renders use explicit reload.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [api]);

  return (
    <View style={styles.screen}><ScrollView style={styles.scroll} keyboardShouldPersistTaps="handled" contentContainerStyle={[
      styles.content, { paddingTop: insets.top + spacing.lg, paddingBottom: insets.bottom + spacing.xl },
    ]}>
      <StatusBar style="dark" />
      <Entrance>
        <Text style={styles.eyebrow}>YOUR SPACE</Text>
        <Text accessibilityRole="header" style={styles.title}>Rider details</Text>
      </Entrance>
      {!api ? <StateNotice title="Rider details unavailable" message="Rider details are not available in this build. Please try a configured development build." /> : <>
        <Text style={styles.body}>Edit your name, riding type and optional vehicle details.</Text>
        {notice ? <StateNotice {...notice} kind={notice.error ? "error" : "info"} /> : null}
        {!opened && !blocked ? busy === "open" ? <View style={styles.loadingRow}>
          <ActivityIndicator color={colors.brand} /><Text style={styles.body}>Loading your details…</Text>
        </View> : <Button label="Try loading details again" onPress={() => { void request("open"); }} /> : null}
        {opened ? <>
          {record ? <View style={styles.photoCard}>
            {photoUri ? <Image source={{ uri: photoUri }} style={styles.photo} accessibilityLabel="Your profile picture" /> :
              <View style={styles.photoPlaceholder}><Text style={styles.body}>No picture yet</Text></View>}
            <Button label={photoUri ? "Change picture" : "Add picture"} loadingLabel="Saving picture…" loading={photoBusy}
              disabled={photoBusy || !!busy} onPress={() => { void choosePhoto(); }} />
            {photoUri ? <Button label="Remove picture" variant="text" disabled={photoBusy || !!busy}
              onPress={() => { void removePhoto(); }} /> : null}
          </View> : null}
          <TextField label="Display name" value={displayName} onChangeText={(value) => { setDisplayName(value); edited(); }} editable={!busy} autoCapitalize="words" accessibilityHint="Required. Up to 80 characters." />
          <View style={styles.choices}>
            <Text style={styles.label}>Riding type (required)</Text>
            {(["motorcycle", "bicycle"] as const).map((choice) => <Pressable key={choice} accessibilityRole="radio"
              accessibilityLabel={choice === "motorcycle" ? "Motorcycle" : "Bicycle"}
              accessibilityState={{ checked: riderType === choice, disabled: !!busy }} disabled={!!busy}
              onPress={() => { setRiderType(choice); edited(); }} style={[styles.choice, riderType === choice && styles.selected]}>
              <Text style={styles.body}>{riderType === choice ? "●" : "○"} {choice === "motorcycle" ? "Motorcycle" : "Bicycle"}</Text>
            </Pressable>)}
          </View>
          <TextField label="Vehicle details (optional)" value={vehicleDescription} onChangeText={(value) => { setVehicleDescription(value); edited(); }} editable={!busy} multiline accessibilityHint="Up to 160 characters. Leave blank to clear saved vehicle details." />
          <Button label="Save details" loadingLabel="Saving details…" loading={busy === "save"} disabled={!!busy || reloadRequired} onPress={() => { void request("save"); }} />
          {reloadRequired ? <Button label="Reload saved details" loadingLabel="Reloading details…" loading={busy === "open"} onPress={() => { void request("open"); }} /> : null}
        </> : null}
      </>}
      {process.env.EXPO_PUBLIC_GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED === "true" ? <View style={styles.accountCard}>
        <Text accessibilityRole="header" style={styles.sectionTitle}>Deactivate account</Text>
        <Text style={styles.body}>This blocks your access and signs out every session. Your account and shared ride data are retained. You can recover within 30 days using your password and a fresh test code.</Text>
        {!deactivationChallenge ? <>
          <TextField label="Confirm password" value={deactivationPassword} onChangeText={setDeactivationPassword}
            secureTextEntry editable={!deactivationBusy} />
          <Button label="Continue deactivation" loadingLabel="Checking password…" loading={deactivationBusy}
            disabled={!deactivationPassword || deactivationBusy} onPress={() => { void (async () => {
              setDeactivationBusy(true); setDeactivationError("");
              try { setDeactivationChallenge(await startDeactivation(deactivationPassword)); setDeactivationPassword(""); }
              catch (error) { setDeactivationError(error instanceof Error ? error.message : "Could not start deactivation."); }
              finally { setDeactivationBusy(false); }
            })(); }} />
        </> : <>
          <TextField label="Test code" value={deactivationCode} onChangeText={(value) => setDeactivationCode(value.replace(/\D/g, "").slice(0, 6))}
            keyboardType="number-pad" maxLength={6} editable={!deactivationBusy} placeholder="222222" />
          <Button label="Deactivate account" loadingLabel="Deactivating…" loading={deactivationBusy}
            disabled={deactivationCode.length !== 6 || deactivationBusy} onPress={() => { void (async () => {
              setDeactivationBusy(true); setDeactivationError("");
              try { await confirmDeactivation(deactivationChallenge, deactivationCode); }
              catch (error) { setDeactivationError(error instanceof Error ? error.message : "Could not confirm deactivation."); }
              finally { setDeactivationBusy(false); }
            })(); }} />
          <Button label="Start again" variant="text" disabled={deactivationBusy} onPress={() => {
            setDeactivationChallenge(""); setDeactivationCode(""); setDeactivationError("");
          }} />
        </>}
        {deactivationError ? <Text accessibilityRole="alert" style={styles.error}>{deactivationError}</Text> : null}
      </View> : null}
      {process.env.EXPO_PUBLIC_GROUPIFY_DEV_ACCOUNT_ERASURE_ENABLED === "true" ? <View style={styles.accountCard}>
        <Text accessibilityRole="header" style={styles.sectionTitle}>Request account deletion</Text>
        <Text style={styles.body}>This signs you out and stops account access now. Your data is scheduled for deletion after the 30-day recovery period. Shared ride and safety records may be retained or redacted under the retention policy and a valid legal hold. Deletion is not immediate.</Text>
        {!deletionChallenge ? <>
          <TextField label="Confirm password for deletion" value={deletionPassword} onChangeText={setDeletionPassword}
            secureTextEntry editable={!deletionBusy} />
          <Button label="Continue deletion request" loadingLabel="Checking password…" loading={deletionBusy}
            disabled={!deletionPassword || deletionBusy} onPress={() => { void (async () => {
              setDeletionBusy(true); setDeletionError("");
              try { setDeletionChallenge(await startDeletion(deletionPassword)); setDeletionPassword(""); }
              catch (error) { setDeletionError(error instanceof Error ? error.message : "Could not start deletion."); }
              finally { setDeletionBusy(false); }
            })(); }} />
        </> : <>
          <TextField label="Test code for deletion" value={deletionCode} onChangeText={(value) => setDeletionCode(value.replace(/\D/g, "").slice(0, 6))}
            keyboardType="number-pad" maxLength={6} editable={!deletionBusy} placeholder="222222" />
          <Button label="Confirm deletion request" loadingLabel="Requesting deletion…" loading={deletionBusy}
            disabled={deletionCode.length !== 6 || deletionBusy} onPress={() => { void (async () => {
              setDeletionBusy(true); setDeletionError("");
              try { await confirmDeletion(deletionChallenge, deletionCode); }
              catch (error) { setDeletionError(error instanceof Error ? error.message : "Could not confirm deletion."); }
              finally { setDeletionBusy(false); }
            })(); }} />
          <Button label="Start again" variant="text" disabled={deletionBusy} onPress={() => {
            setDeletionChallenge(""); setDeletionCode(""); setDeletionError("");
          }} />
        </>}
        {deletionError ? <Text accessibilityRole="alert" style={styles.error}>{deletionError}</Text> : null}
      </View> : null}
      <SignOutButton />
    </ScrollView><BottomTabs active="profile" bottomInset={insets.bottom} /></View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  scroll: { flex: 1 },
  content: { width: "100%", maxWidth: 520, alignSelf: "center", paddingHorizontal: spacing.xl, gap: spacing.lg },
  eyebrow: { ...typography.caption, color: colors.brand, letterSpacing: 1.3 },
  title: { ...typography.display, color: colors.text },
  body: { ...typography.body, color: colors.text },
  label: { ...typography.bodySmall, color: colors.text },
  loadingRow: { flexDirection: "row", alignItems: "center", gap: spacing.md, padding: spacing.lg },
  choices: { gap: spacing.sm, backgroundColor: colors.surface, borderColor: colors.border, borderWidth: 1, borderRadius: radius.xl, padding: spacing.lg },
  photoCard: { alignItems: "center", gap: spacing.md, padding: spacing.lg, borderWidth: 1, borderColor: colors.border, borderRadius: radius.xl, backgroundColor: colors.surface },
  photo: { width: 144, height: 144, borderRadius: 72 },
  photoPlaceholder: { width: 144, height: 144, borderRadius: 72, borderWidth: 1, borderColor: colors.border,
    backgroundColor: colors.background, alignItems: "center", justifyContent: "center" },
  choice: { minHeight: 48, padding: spacing.md, borderWidth: 1, borderColor: colors.textMuted, borderRadius: radius.lg, backgroundColor: colors.surface },
  selected: { borderColor: colors.brand, borderWidth: 2 },
  accountCard: { gap: spacing.md, padding: spacing.lg, borderWidth: 1, borderColor: colors.border, borderRadius: radius.xl, backgroundColor: colors.surface },
  sectionTitle: { ...typography.heading3, color: colors.text },
  error: { ...typography.bodySmall, color: colors.dangerText },
});
