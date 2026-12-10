const http = require("node:http");

const server = http.createServer((request, response) => {
  response.setHeader("content-type", "application/json");
  if (request.method === "POST" && request.url === "/collection/token/") {
    response.writeHead(200);
    response.end(JSON.stringify({access_token: "emulator-test-token"}));
    return;
  }
  const match = request.url.match(/^\/collection\/v1_0\/requesttopay\/([0-9a-f-]+)$/i);
  if (request.method === "GET" && match) {
    response.writeHead(200);
    response.end(JSON.stringify({
      status: "SUCCESSFUL",
      amount: "2500",
      currency: "XAF",
      externalId: match[1],
    }));
    return;
  }
  response.writeHead(404);
  response.end(JSON.stringify({error: "not-found"}));
});

server.listen(9098, "127.0.0.1", () => {
  process.stdout.write("Mock MTN provider listening on 127.0.0.1:9098\n");
});
