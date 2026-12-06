// The policy alone: no WebView.
import { expect } from "std/test";
import { NavigationPolicy, NavigationRequest, NavigationTarget, navigationPolicy, opensOutside } from "../src/navigation.zs";

function named(policy: NavigationPolicy): String {
  match (policy) {
    allow => {
      return "allow";
    }
    load => {
      return "load";
    }
    download => {
      return "download";
    }
    cancel => {
      return "cancel";
    }
    openOutside => {
      return "openOutside";
    }
  }
}

function decide(in scheme: String, in host: String, target: NavigationTarget, download: boolean): String {
  const request = NavigationRequest({ scheme: copy scheme, host: copy host, target: target, download: download });
  return named(navigationPolicy(in request));
}

test "the app's page loads in the main frame" {
  expect(decide("zapp", "app", NavigationTarget.mainFrame, false)).toEqual("load");
}

test "the main frame doesn't leave the app origin: web and mail links open outside" {
  expect(decide("https", "example.com", NavigationTarget.mainFrame, false)).toEqual("openOutside");
  expect(decide("http", "example.com", NavigationTarget.mainFrame, false)).toEqual("openOutside");
  expect(decide("mailto", "", NavigationTarget.mainFrame, false)).toEqual("openOutside");
  expect(decide("zapp", "other", NavigationTarget.mainFrame, false)).toEqual("cancel");
  expect(decide("file", "", NavigationTarget.mainFrame, false)).toEqual("cancel");
}

test "iframes load anything; they can't reach the bridge" {
  expect(decide("https", "example.com", NavigationTarget.iframe, false)).toEqual("allow");
  expect(decide("about", "", NavigationTarget.iframe, false)).toEqual("allow");
}

test "a new window never opens a WebView" {
  expect(decide("https", "example.com", NavigationTarget.newWindow, false)).toEqual("openOutside");
  expect(decide("zapp", "app", NavigationTarget.newWindow, false)).toEqual("cancel");
}

test "only a blob: or data: download in the main frame saves" {
  expect(decide("blob", "", NavigationTarget.mainFrame, true)).toEqual("download");
  expect(decide("data", "", NavigationTarget.mainFrame, true)).toEqual("download");
  expect(decide("blob", "", NavigationTarget.iframe, true)).toEqual("cancel");
  expect(decide("zapp", "app", NavigationTarget.mainFrame, true)).toEqual("cancel");
  expect(decide("https", "example.com", NavigationTarget.mainFrame, true)).toEqual("cancel");
}

test "no URL goes nowhere" {
  expect(decide("", "", NavigationTarget.mainFrame, false)).toEqual("cancel");
  expect(decide("", "", NavigationTarget.iframe, false)).toEqual("cancel");
}

test "only web and mail schemes open outside" {
  expect(opensOutside("https")).toEqual(true);
  expect(opensOutside("javascript")).toEqual(false);
  expect(opensOutside("")).toEqual(false);
}
