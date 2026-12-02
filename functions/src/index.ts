import { onRequest } from "firebase-functions/v2/https";

const OPENROUTER_API_KEY = process.env.OPENROUTER_API_KEY as string;

export const aiProxy = onRequest(
  {
    cors: ["https://chefkitchen.web.app", "https://chefkitchen.firebaseapp.com"], // your domains
  },
  async (req, res) => {
    if (req.method === "OPTIONS") {
      res.set("Access-Control-Allow-Origin", "*");
      res.set("Access-Control-Allow-Headers", "Content-Type");
      res.status(204).send("");
      return;
    }

    try {
      const { messages, model = "deepseek/deepseek-chat-v3-0324:free" } = req.body;

      const r = await fetch("https://openrouter.ai/api/v1/chat/completions", {
        method: "POST",
        headers: {
          "Authorization": `Bearer ${OPENROUTER_API_KEY}`,
          "Content-Type": "application/json",
          "HTTP-Referer": "https://chefkitchen.web.app",
          "X-Title": "ChefMate",
        },
        body: JSON.stringify({
          model,
          messages,
          temperature: 0.7,
          max_tokens: 1500,
        }),
      });

      const data = await r.json();
      res.json(data);
    } catch (e: any) {
      res.status(500).json({ error: e.message });
    }
  }
);
