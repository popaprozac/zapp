// The user's languages and region, as Settings lists them. Windows shows itself
// in the first one only after they sign in again; an app needn't wait.

import console from "../console.zs";
import { Locale } from "../host.zs";
import windows from "./languages.h";

export function locale(): Locale {
  match (attempt preferred()) {
    success(found) => return found;
    failure(code) => {
      console.log(`Windows didn't say which languages the user reads (error ${code})`);
      return Locale({ languages: Array<String>(), region: "" });
    }
  }
}

function preferred(): Locale throws windows.HRESULT {
  const user = try windows.RoGetActivationFactory<windows.IGlobalizationPreferencesStatics>("Windows.System.UserProfile.GlobalizationPreferences");
  const all = try user.get_Languages();
  const count = try all.get_Size();
  let languages = Array<String>();
  let index: u32 = 0;
  while (index < count) {
    languages.push(try all.GetAt(index));
    index = index + 1;
  }
  return Locale({ languages: languages, region: try user.get_HomeGeographicRegion() });
}
