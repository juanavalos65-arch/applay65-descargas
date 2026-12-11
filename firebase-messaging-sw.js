importScripts("https://www.gstatic.com/firebasejs/10.12.2/firebase-app-compat.js");
importScripts("https://www.gstatic.com/firebasejs/10.12.2/firebase-messaging-compat.js");

firebase.initializeApp({
  projectId: "sos-auto-18e1c",
  authDomain: "sos-auto-18e1c.firebaseapp.com",
  storageBucket: "sos-auto-18e1c.firebasestorage.app"
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage(function(payload) {
  const notificationTitle = (payload.notification && payload.notification.title) || "Alerta S.O.S. Auto";
  const notificationOptions = {
    body: (payload.notification && payload.notification.body) || "Nueva alerta vial en tu zona.",
    icon: "icons/Icon-192.png"
  };
  self.registration.showNotification(notificationTitle, notificationOptions);
});
