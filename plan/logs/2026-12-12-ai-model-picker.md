# AI settings: model list and readable errors — December 12

Branch: `apple-native`. Scope: `AIClient` (GameSyncCore) and the macOS AI settings.

## Problem

- OpenAI analysis failed with HTTP 400. The status line showed only `{…`, because the error was the first 200 bytes of raw JSON on one line.
- The client always sent `temperature: 0.2`. Current OpenAI models accept only the default temperature and reject other values with HTTP 400. This is the likely cause. It is not confirmed, because the full error text was not visible.
- The model was a free text field. A wrong model name was only found when analysis ran.

## Changes

- The `openai` provider sends no `temperature`. The other providers still get 0.2.
- `AIClient.listModels`: `GET /models`, with the auth headers for each wire format.
  - OpenAI: non-chat models are removed (embeddings, speech, image, moderation, realtime, and similar).
  - Gemini: the `models/` prefix is removed.
  - The newest models come first when the provider sends dates.
- `AIClient.errorMessage`: shows the provider's own error message for the OpenAI/Anthropic/xAI, Gemini and Ollama error formats.
- Settings follow the order key → Test Connection → Model.
  - Test Connection loads the model list (this checks the key), then sends a one-line check to the selected model.
  - If the saved model is not in the list, it changes to the provider default, or to the newest listed model.
  - A key, provider or endpoint change clears the list.
  - When the settings open with a saved key, the list loads quietly.
- Model is a picker of the loaded models. A saved model that is not in the list stays visible as "(not available)".
- The status line shows up to 3 lines, and the text can be selected.

## Checks

Host: macOS 27.3 arm64, Xcode 27.2.

- `xcodebuild -scheme GameSyncMac build`: **BUILD SUCCEEDED**.
- `swift test --filter IntegrationsTests`: 9/9 passed. This includes new tests for model-list parsing and error extraction.
- Live call to OpenAI: not done (no key available to the agent). iOS target not rebuilt; it calls the unchanged `testConnection` API.
