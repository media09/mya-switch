const admin = require("firebase-admin");

async function main() {
  const action = process.argv[2];
  const uid = process.argv[3];
  if (!["grant", "revoke"].includes(action) || !uid) {
    throw new Error("Usage: node scripts/manage-admin.js <grant|revoke> <FIREBASE_AUTH_UID>");
  }

  admin.initializeApp({credential: admin.credential.applicationDefault()});
  const user = await admin.auth().getUser(uid);
  const claims = {...(user.customClaims || {})};
  if (action === "grant") {
    claims.admin = true;
  } else {
    delete claims.admin;
  }
  await admin.auth().setCustomUserClaims(uid, claims);
  console.log("Admin claim " + (action === "grant" ? "granted to " : "removed from ") + uid);
  console.log("The user must refresh their Firebase ID token (sign out/in) for the claim to appear.");
  await admin.app().delete();
}

main().catch((error) => {
  console.error(error.message || error);
  process.exitCode = 1;
});
