import { useFonts } from "expo-font";
import { Inter_300Light } from "@expo-google-fonts/inter/300Light";
import { Inter_400Regular } from "@expo-google-fonts/inter/400Regular";
import { Inter_500Medium } from "@expo-google-fonts/inter/500Medium";
import { Inter_600SemiBold } from "@expo-google-fonts/inter/600SemiBold";
import { Inter_700Bold } from "@expo-google-fonts/inter/700Bold";
import { Inter_800ExtraBold } from "@expo-google-fonts/inter/800ExtraBold";
import { AccountAuthProvider, useAccountAuth } from "../lib/account-auth";
import { Stack } from "expo-router";
import { SafeAreaProvider } from "react-native-safe-area-context";

import { StateScreen } from "../components/StateScreen";
import { Button } from "../components/Button";


function AuthNavigator() {
  const { isLoaded, isSignedIn, sessionUnavailable, retrySession } = useAccountAuth();

  if (!isLoaded) {
    return <StateScreen kind="loading" title="Loading your session" message="Checking your sign-in status…" />;
  }
  if (sessionUnavailable) {
    return <StateScreen kind="error" title="Unable to check your session" message="Connect to the sign-in service and try again.">
      <Button label="Retry session check" onPress={() => void retrySession()} />
    </StateScreen>;
  }

  return (
    <Stack screenOptions={{ headerShown: false }}>
      <Stack.Protected guard={!isSignedIn}>
        <Stack.Screen name="index" />
      </Stack.Protected>
      <Stack.Protected guard={!!isSignedIn}>
        <Stack.Screen name="home" />
        <Stack.Screen name="profile" />
        <Stack.Screen name="rides" />
      </Stack.Protected>
    </Stack>
  );
}

function Startup() {
  const [fontsLoaded, fontError] = useFonts({
    Inter_300Light, Inter_400Regular, Inter_500Medium,
    Inter_600SemiBold, Inter_700Bold, Inter_800ExtraBold,
  });

  if (fontError) {
    return <StateScreen kind="error" fontsReady={false} title="Unable to load Groupify" message="App fonts could not be loaded. Please restart Groupify." />;
  }
  if (!fontsLoaded) {
    return <StateScreen kind="loading" fontsReady={false} title="Loading Groupify" message="Preparing the app…" />;
  }

  return <AccountAuthProvider><AuthNavigator /></AccountAuthProvider>;
}

export default function RootLayout() {
  return <SafeAreaProvider><Startup /></SafeAreaProvider>;
}
