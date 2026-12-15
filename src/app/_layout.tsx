import { useFonts } from "expo-font";
import { Montserrat_400Regular } from "@expo-google-fonts/montserrat/400Regular";
import { Montserrat_500Medium } from "@expo-google-fonts/montserrat/500Medium";
import { Montserrat_500Medium_Italic } from "@expo-google-fonts/montserrat/500Medium_Italic";
import { Montserrat_600SemiBold } from "@expo-google-fonts/montserrat/600SemiBold";
import { Montserrat_700Bold } from "@expo-google-fonts/montserrat/700Bold";
import { Montserrat_800ExtraBold } from "@expo-google-fonts/montserrat/800ExtraBold";
import { AccountAuthProvider, useAccountAuth } from "../lib/account-auth";
import { Stack } from "expo-router";
import { SafeAreaProvider } from "react-native-safe-area-context";

import { Splash } from "../components/Splash";
import { Button } from "../components/Button";

// Tab roots are swapped with router.replace; a fade reads as a tab change rather than a forward push.
const tabScreen = { animation: "fade" } as const;

function AuthNavigator() {
  const { isLoaded, isSignedIn, sessionUnavailable, retrySession } = useAccountAuth();

  if (!isLoaded) {
    return <Splash title="Loading your session" message="Checking your sign-in status…" />;
  }
  if (sessionUnavailable) {
    return <Splash kind="error" title="Unable to check your session" message="Connect to the sign-in service and try again.">
      <Button label="Retry session check" onPress={() => void retrySession()} style={{ alignSelf: "stretch", marginTop: 8 }} />
    </Splash>;
  }

  return (
    <Stack screenOptions={{ headerShown: false }}>
      <Stack.Protected guard={!isSignedIn}>
        <Stack.Screen name="index" />
      </Stack.Protected>
      <Stack.Protected guard={!!isSignedIn}>
        <Stack.Screen name="home" options={tabScreen} />
        <Stack.Screen name="groups" options={tabScreen} />
        <Stack.Screen name="rides" options={tabScreen} />
        <Stack.Screen name="profile" options={tabScreen} />
      </Stack.Protected>
    </Stack>
  );
}

function Startup() {
  const [fontsLoaded, fontError] = useFonts({
    Montserrat_400Regular, Montserrat_500Medium, Montserrat_500Medium_Italic,
    Montserrat_600SemiBold, Montserrat_700Bold, Montserrat_800ExtraBold,
  });

  if (fontError) {
    return <Splash kind="error" fontsReady={false} title="Unable to load Groupify" message="App fonts could not be loaded. Please restart Groupify." />;
  }
  if (!fontsLoaded) {
    return <Splash fontsReady={false} title="Loading Groupify" message="Preparing the app…" />;
  }

  return <AccountAuthProvider><AuthNavigator /></AccountAuthProvider>;
}

export default function RootLayout() {
  return <SafeAreaProvider><Startup /></SafeAreaProvider>;
}
