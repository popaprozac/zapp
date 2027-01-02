// Opening the app when the user logs in: System Settings lists it under Login
// Items, by its name and icon, and the user can turn it off there.

import { build } from "std/build";
import { thread } from "std/thread";
import AppKit from "AppKit/AppKit.h";
import Service from "ServiceManagement/ServiceManagement.h";
import console from "../console.zs";

// Four letters each, in Apple events: keyAEPropData and keyAELaunchedAsLogInItem.
const ABOUT: u32 = 1886545012;      // "prdt"
const AT_LOGIN: u32 = 1818716532;   // "lgit"

@thread(main)
export function opensAtLogin(): Option<boolean> {
  if comptime (!build.release) return Option.none;
  return Option.some(Service.SMAppService.mainAppService.status == Service.SMAppServiceStatusEnabled);
}

@thread(main)
export function setOpensAtLogin(on: boolean): void {
  const app = Service.SMAppService.mainAppService;
  if (!on) {
    match (attempt app.unregisterAndReturnError()) {
      success => {}
      failure(problem) => said(in problem);
    }
    return;
  }
  match (attempt app.registerAndReturnError()) {
    success => {}
    failure(problem) => {
      if (app.status != Service.SMAppServiceStatusRequiresApproval) said(in problem);
    }
  }
  if (app.status == Service.SMAppServiceStatusRequiresApproval) Service.SMAppService.openSystemSettingsLoginItems();
}

function said(in problem: AppKit.NSError): void {
  const reason: String = problem.localizedDescription;
  console.log(`Opening at log-in couldn't be changed: ${reason}`);
}

// What launched the app, asked while it finishes launching.
@thread(main)
export function launchedAtLogin(): boolean {
  const event = AppKit.NSAppleEventManager.sharedAppleEventManager().currentAppleEvent;
  if (event == null) return false;
  const how = event.paramDescriptorForKeyword(ABOUT);
  return how != null && how.enumCodeValue == AT_LOGIN;
}
