// The settings window's page: no framework.
import { connect } from "@zapp/client";

const { size, color } = connect("settings").signals;   // the Bridge named "settings" in pages.zx

const slider = document.querySelector<HTMLInputElement>("#size")!;
slider.oninput = () => size.set(slider.valueAsNumber);
size.subscribe((points) => {
  slider.value = String(points);
  document.querySelector("output")!.textContent = `${points} pt`;
});

for (const choice of document.querySelectorAll<HTMLInputElement>("[name=color]")) {
  choice.onchange = () => color.set(choice.value);
  color.subscribe((value) => (choice.checked = value === choice.value));
}
