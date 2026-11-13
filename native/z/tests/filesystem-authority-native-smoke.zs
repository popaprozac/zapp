import Foundation from "Foundation/Foundation.h";
import process from "std/process";
import { thread } from "std/thread";
import { ApplicationPaths } from "../api/zapp/service.zs";
import { createFilesystemAuthority } from "../framework/filesystem-authority.zs";
import { macOSFilesystemAuthorityBackend } from "../framework/platform/macos/filesystem-authority-backend.zs";

// Fixture: <root>/note.txt plus <root>/escape -> /etc.
function prepare(in root: Foundation.NSString): boolean on thread.main = raw objc {
  NSFileManager *files = [NSFileManager defaultManager];
  if (![files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL]) return false;
  if (![@"ok" writeToFile:[root stringByAppendingPathComponent:@"note.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL]) return false;
  return [files createSymbolicLinkAtPath:[root stringByAppendingPathComponent:@"escape"] withDestinationPath:@"/etc" error:NULL];
}

// The real macOS canonicalizer: a symlink or `..` cannot leave a granted
// directory, and a sibling sharing its name prefix is not inside it.
function main(): i32 on thread.main {
  const args = process.args();
  if (args.length != 1) return 1;
  const scratch = copy args[0];
  const root = `${scratch}/granted`;
  const nativeRoot: Foundation.NSString = copy root;
  if (!prepare(in nativeRoot)) return 2;
  const paths = ApplicationPaths({
    executable: `${scratch}/app`,
    resources: `${scratch}/resources`,
    data: `${scratch}/data`,
    config: `${scratch}/config`,
    cache: `${scratch}/cache`,
  });
  let authority = createFilesystemAuthority(in paths);
  authority.start(macOSFilesystemAuthorityBackend());
  match (attempt authority.grantDirectory(in root)) {
    success => {}
    failure(_) => return 3;
  }
  const note = `${root}/note.txt`;
  match (attempt authority.authorize(in note)) {
    success(_) => {}
    failure(_) => return 4;
  }
  const symlinkEscape = `${root}/escape/hosts`;
  match (attempt authority.authorize(in symlinkEscape)) {
    success(_) => return 5;
    failure(_) => {}
  }
  const parentEscape = `${root}/../outside.txt`;
  match (attempt authority.authorize(in parentEscape)) {
    success(_) => return 6;
    failure(_) => {}
  }
  const sibling = `${root}-sibling/note.txt`;
  match (attempt authority.authorize(in sibling)) {
    success(_) => return 7;
    failure(_) => {}
  }
  authority.stop();
  return 0;
}
