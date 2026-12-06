[Українська](README.md) · **English**

# Autonomy (UAutonomy)

A free offline survival library for Ukraine. The app works without internet or power: urgent "what to do now" cards, offline maps with shelters, encyclopedias, and an AI assistant that answers in Ukrainian right on your phone or computer. No ads, no accounts.

Website and downloads: [uautonomy.app/en](https://uautonomy.app/en) · in Ukrainian: [uautonomy.app](https://uautonomy.app)

> In an emergency, call **112** (103 ambulance, 101 State Emergency Service). The medical cards follow Order No. 441 of Ukraine's Ministry of Health, but no doctor has checked them, and no deminer has checked the mine safety cards. The app marks this on every such card. AI answers can be wrong.

## Install

| Platform | Where to get it |
|---|---|
| Windows 10 and 11 | [Microsoft Store](https://apps.microsoft.com/detail/9ND0BDP276VT) (updates itself) or the [installer](https://uautonomy.app/windows). The installer sets the app up for your user only and needs no admin rights. |
| Android | Download the [APK](https://uautonomy.app/android) or get it from [Releases](https://github.com/louraider/UAutonomy/releases). The main APK for 64-bit phones is about 20 MB. Older 32-bit phones get a separate APK without the AI assistant. |
| iPhone, iPad | In progress, see [docs/ios.md](docs/ios.md). For now an iPhone can open the maps in a browser through "Share" from another device on the same Wi-Fi network. |

The app is not on Google Play yet.

The urgent cards work right after installation. Maps, encyclopedias and the AI model need a one-time download while you have internet: on the first screen tap "Get ready to work offline", choose your region and download the set. You can also do it later on the "Downloads" tab.

## What's inside

- **60 "what to do now" cards**: bleeding, CPR with a metronome, burns, air raid alerts, shelters, mines, blackouts, water, heating, house fire, radiation accident, panic attack and more. The medical cards follow Ministry of Health Order No. 441, with the order's original text under the steps. The app can read card steps aloud offline (in Ukrainian).
- **Offline maps** of every region, Kyiv and Crimea, based on OpenStreetMap. The map shows shelters, "invincibility points" (heated centres with power and connectivity), hospitals, pharmacies, water and fuel stations. For several cities and communities it also uses official open data on shelters. The "Nearest shelter" button uses GPS without Google services.
- **Encyclopedias** from Kiwix: Ukrainian Wikipedia (several sizes) and its Medicine section, Ukrainian Wikibooks, and the English-language MDWiki medical encyclopedia and Appropedia.
- **On-device AI assistant**: Gemma 4 E2B on phones; MamayLM 12B on PCs, or Gemma 4 E4B on weaker machines. It answers from the library's material and shows the source. For medical questions it shows the cards instead of retelling them in its own words. Every answer has a "Report this answer" button.
- **Personal notes on the device**: a family plan (contacts and where to meet when the network is down), a medical card, a go-bag checklist, and your own places on the map. All of this stays in the app's folder.
- **Sharing without internet**: pass the app, maps and packs to another device over local Wi-Fi, connecting by QR code.
- **English version** for foreigners in Ukraine: the interface and all cards. The language follows the device language and can be changed in Settings. Encyclopedias, the AI assistant and map labels stay in Ukrainian; questions to the assistant typed in Latin script get matching cards instead of an AI answer.

Content packs are signed with Ed25519, and the app checks the signature before installing them.

## Privacy

No account needed. The app sends anonymous usage statistics (Aptabase, EU servers, no device ID or IP address) only with your consent, and you can turn them off in Settings. Details: [uautonomy.app/privacy](https://uautonomy.app/privacy) (in Ukrainian).

## How it's built

| Part | Technology |
|---|---|
| UI | Flutter (`app/`) |
| Core | Rust (`core/`), connected through `flutter_rust_bridge` |
| AI | llama.cpp via `llamadart`, GGUF models |
| Reference library | ZIM, with our own Rust reader |
| Maps | OpenStreetMap, PMTiles |
| Hub | `core/crates/uautonomy-hub`: serves packs on a local network from a Raspberry Pi or home server |

GitHub Actions (`.github/workflows/`) builds the app, runs tests on an Android emulator and on Windows, and builds the map and model packs. The documentation in [docs/](docs/) is in Ukrainian.

## Licenses

- **Code**: [Apache-2.0](LICENSE).
- **Content** has its own licenses: OpenStreetMap maps (ODbL), encyclopedias (CC BY-SA), official shelter data (CC BY 4.0). See [CONTENT-LICENSES.md](CONTENT-LICENSES.md).
- **AI models**: Gemma 4 is under Apache-2.0. MamayLM 12B is under the Gemma Terms of Use: the model pack includes a NOTICE and the terms, and the use restrictions are part of the app's terms. See [docs/licenses/mamaylm.md](docs/licenses/mamaylm.md).

The code is open so anyone can check what the app does, and so the Windows builds can be signed for free through the SignPath Foundation.

## Contact

Email: [support@uautonomy.app](mailto:support@uautonomy.app). Bugs and ideas: [Issues](https://github.com/louraider/UAutonomy/issues). News: [Telegram](https://t.me/uatonomy) (in Ukrainian). Support the project: [uautonomy.app/pidtrymaty](https://uautonomy.app/pidtrymaty).
