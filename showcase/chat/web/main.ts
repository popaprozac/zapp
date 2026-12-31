// The main window's page: its room, and the connection to the server. It passes
// each event to Z, which tells every window, and sends what Z gives it.
import { connect as connectBridge } from "@zapp/client";
import "./app.ts";
import { connect } from "./connection.ts";

const zapp = connectBridge("main");
const connection = connect({
  heard: (event) => zapp.channels.heard.post(event),
  lost: () => zapp.channels.lost.post({}),
});
zapp.channels.outgoing.listen((ask) => connection.send(ask));
