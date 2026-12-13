// EchoWP ToDo – Push bei neuem Eintrag.
// Sobald jemand ein ToDo oder etwas für den Einkauf einträgt, bekommen alle Handys der Familie
// eine stille Nachricht (FCM-Thema "fam_<Familiencode>"). Die App zeigt daraus die Mitteilung an –
// nur bei den anderen, nicht bei der Person, die eingetragen hat – und aktualisiert die Widgets.
const { onDocumentCreated } = require("firebase-functions/v2/firestore");
const { setGlobalOptions } = require("firebase-functions/v2");
const { initializeApp } = require("firebase-admin/app");
const { getMessaging } = require("firebase-admin/messaging");

initializeApp();
// Gleiche Region wie die Firestore-Datenbank (Anleitung: europe-west3 = Frankfurt)
setGlobalOptions({ region: "europe-west3", maxInstances: 2 });

exports.neuerEintrag = onDocumentCreated("families/{fid}/items/{iid}", async (event) => {
  const d = event.data && event.data.data();
  if (!d) return;
  await getMessaging().send({
    topic: `fam_${event.params.fid}`,
    data: {
      typ: "neu",
      id: event.params.iid,
      liste: String(d.list || "todo"),
      text: String(d.text || "").slice(0, 200),
      von: String(d.createdBy || ""),
      name: String(d.createdByName || ""),
    },
    android: { priority: "high", ttl: 6 * 60 * 60 * 1000 },
  });
});
