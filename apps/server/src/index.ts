import "dotenv/config";

import cors from "cors";
import express from "express";

import { connectDatabase } from "./config/database.js";

const app = express();

app.use(cors());
app.use(express.json());

app.get("/api/health", (req, res) => {
  res.json({
    status: "ok"
  });
});

const PORT = process.env.PORT ? Number(process.env.PORT) : 3000;

async function start() {
  await connectDatabase();

  app.listen(PORT, () => {
    console.log(`Server running on http://localhost:${PORT}`);
  });
}

start().catch((error) => {
  console.error("Failed to start server:", error);
  process.exit(1);
});