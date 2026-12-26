// Hilfsprozess für windows_device_key_test.dart: echter Server-Code (Machines, verifyDeviceKey) mit Datenbank im Speicher.
// Aufruf: node windows_test_server.js <Pfad zu HazelnutServer>
const path = require("node:path");
const crypto = require("node:crypto");
const root = path.resolve(process.argv[2]);
const { req } = require(path.join(root, "test/helpers/setup.js"));
const { createModels } = require(path.join(root, "test/helpers/fakeModel.js"));
const { WebSocketServer } = require(path.join(root, "node_modules/ws"));
const { createActor } = require(path.join(root, "node_modules/xstate"));
const { mainMachine } = req("machines/mainMachine.js");
const { attachClient } = req("util/MessageRouter.js");
const { verifyDeviceKey } = req("util/CryptUtils.js");

const { User, Chat, Message } = createModels();
const reply = (value) => process.stdout.write(JSON.stringify(value) + "\n");

const wss = new WebSocketServer({ host: "127.0.0.1", port: 0 }, () => reply({
    port: wss.address().port,
    serverKey: crypto.createPublicKey({ key: Buffer.from(process.env.ED25519_PRIVATE_KEY, "base64"), format: "der", type: "pkcs8" })
        .export({ format: "der", type: "spki" }).subarray(-32).toString("base64"),
}));
wss.on("connection", (client) => attachClient(client, createActor(mainMachine, { input: {
    wss, client, dbConnection: {}, jwtSecretKey: process.env.JWT_SECRET,
    userModel: User, messageModel: Message, chatModel: Chat,
} })));

require("node:readline").createInterface({ input: process.stdin }).on("line", (line) => {
    const { op, ...data } = JSON.parse(line);
    if (op === "users") reply(User.rows);
    if (op === "verify") reply(data.items.map((i) => verifyDeviceKey(i, i.userId, Buffer.from(i.sessionKey, "base64"))));
    if (op === "raw") { // Signaturen als r||s, die der Client in DER umwandeln muss
        const { publicKey, privateKey } = crypto.generateKeyPairSync("ec", { namedCurve: "P-256" });
        const sessionKey = crypto.randomBytes(32);
        const text = `hazelnut-device-v1||${crypto.createHash("sha256").update(sessionKey).digest("base64")}`;
        const jwk = publicKey.export({ format: "jwk" });
        reply({
            sessionKey: sessionKey.toString("base64"),
            xy: Buffer.concat([Buffer.from(jwk.x, "base64url"), Buffer.from(jwk.y, "base64url")]).toString("base64"),
            signatures: Array.from({ length: data.count }, () =>
                crypto.sign("sha256", Buffer.from(text), { key: privateKey, dsaEncoding: "ieee-p1363" }).toString("base64")),
        });
    }
}).on("close", () => process.exit(0));
