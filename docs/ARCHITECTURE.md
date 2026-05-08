# Whispidik - Architecture Document

## 1. Vision

Whispidik is an iOS custom keyboard app that provides high-quality, on-device speech-to-text transcription. It works across all apps (WhatsApp, Teams, Outlook, Gmail, Claude, etc.) by functioning as a system keyboard. The transcribed text is faithful to the user's words - it does NOT summarize or change meaning - but properly structures the output with correct punctuation, capitalization, and formatting.

## 2. Core Requirements

| Requirement | Description |
|---|---|
| **Custom Keyboard** | iOS Keyboard Extension (UIInputViewController) accessible from any app |
| **On-Device STT** | WhisperKit (CoreML) for offline speech-to-text - no cloud dependency |
| **Faithful Transcription** | Interprets speech without changing meaning; no summarization |
| **Smart Formatting** | Auto-punctuation, exclamations, question marks, paragraph breaks |
| **Vocabulary Learning** | Learns user's vocabulary, proper nouns, frequent words over time |
| **Universal Compatibility** | Works in any text field across all iOS apps |
| **Privacy First** | All processing on-device. Audio never leaves the phone. |

## 3. Architecture Overview

```
┌─────────────────────────────────────────────────────┐
│                  Whispidik App (Host)                │
│  ┌───────────┐  ┌──────────────┐  ┌──────────────┐  │
│  │ Onboarding│  │  Settings    │  │  Vocabulary  │  │
│  │   Flow    │  │  & Config    │  │  Manager UI  │  │
│  └───────────┘  └──────────────┘  └──────────────┘  │
└─────────────────────────────────────────────────────┘
                         │
                    App Group
                  (Shared Data)
                         │
┌─────────────────────────────────────────────────────┐
│            Keyboard Extension (Target)              │
│  ┌───────────────────────────────────────────────┐  │
│  │           KeyboardViewController              │  │
│  │         (UIInputViewController)               │  │
│  └──────────────┬────────────────────────────────┘  │
│                 │                                    │
│  ┌──────────────▼──────────────┐                    │
│  │     Audio Capture Engine    │◄── AVAudioEngine   │
│  │   (Microphone → PCM Buffer) │                    │
│  └──────────────┬──────────────┘                    │
│                 │                                    │
│  ┌──────────────▼──────────────┐                    │
│  │    Speech Recognition       │                    │
│  │    ┌────────────────────┐   │                    │
│  │    │    WhisperKit      │   │◄── CoreML          │
│  │    │  (On-Device STT)   │   │                    │
│  │    └────────────────────┘   │                    │
│  └──────────────┬──────────────┘                    │
│                 │                                    │
│  ┌──────────────▼──────────────┐                    │
│  │   Text Processing Pipeline  │                    │
│  │  ┌────────────────────────┐ │                    │
│  │  │ Punctuation Engine     │ │                    │
│  │  │ Capitalization Engine  │ │                    │
│  │  │ Structure Formatter    │ │                    │
│  │  │ Vocabulary Corrector   │ │                    │
│  │  └────────────────────────┘ │                    │
│  └──────────────┬──────────────┘                    │
│                 │                                    │
│  ┌──────────────▼──────────────┐                    │
│  │    Text Insertion Layer     │                    │
│  │  textDocumentProxy.insert() │                    │
│  └─────────────────────────────┘                    │
└─────────────────────────────────────────────────────┘
```

## 4. Technology Stack

| Component | Technology | Rationale |
|---|---|---|
| **Language** | Swift 5.9+ | Native iOS, best performance |
| **UI Framework** | SwiftUI | Modern, declarative UI |
| **Speech Engine** | WhisperKit (argmaxinc) | On-device Whisper via CoreML, no cloud |
| **Audio Capture** | AVAudioEngine | Low-latency audio pipeline |
| **Storage** | SwiftData / UserDefaults | Vocabulary persistence via App Group |
| **Shared Data** | App Groups | Share data between app and keyboard extension |
| **Min iOS** | iOS 17.0 | Required for WhisperKit CoreML optimizations |
| **Package Manager** | Swift Package Manager | WhisperKit distribution |

## 5. Module Design

### 5.1 Audio Capture Engine (`AudioCaptureEngine`)

Responsibilities:
- Request and manage microphone permission
- Capture audio via AVAudioEngine
- Convert to PCM format (16kHz, mono, Float32) required by Whisper
- Provide real-time audio level feedback (for UI waveform)
- Handle interruptions (phone calls, Siri, etc.)

### 5.2 Speech Recognition Service (`SpeechRecognitionService`)

Responsibilities:
- Initialize WhisperKit with appropriate model size
- Accept audio buffers and produce transcriptions
- Support streaming (partial results) and batch transcription
- Model management (download, cache, select size)
- Language detection / multi-language support (Spanish + English priority)

Model selection strategy:
- iPhone 15 Pro+ → `large-v3` (best accuracy, ~626MB)
- iPhone 13-15 → `small` (good balance, ~466MB)
- iPhone 12 and below → `tiny` (fast, ~75MB)

### 5.3 Text Processing Pipeline (`TextProcessor`)

A chain of processors applied sequentially to raw transcription:

1. **PunctuationEngine** - Adds periods, commas, question marks, exclamation marks based on speech patterns (intonation cues from Whisper output + rule-based heuristics)
2. **CapitalizationEngine** - Capitalizes sentence starts, proper nouns, acronyms
3. **StructureFormatter** - Paragraph breaks on long pauses, list formatting when detected
4. **VocabularyCorrector** - Replaces misrecognized words with learned vocabulary

Key principle: **NO summarization, NO paraphrasing**. The pipeline only adds structure and corrects recognition errors using learned vocabulary.

### 5.4 Vocabulary Learning System (`VocabularyStore`)

Responsibilities:
- Maintain a user dictionary of learned words/phrases
- Track word frequency and confidence scores
- Allow manual additions/corrections from the host app
- Auto-learn from corrections (when user edits transcribed text)
- Persist via SwiftData in shared App Group container

Data model:
```swift
@Model
class VocabularyEntry {
    var word: String           // The correct word/phrase
    var alternatives: [String] // Common misrecognitions
    var frequency: Int         // Usage count
    var confidence: Double     // 0.0 - 1.0
    var category: Category     // .name, .technical, .slang, .custom
    var createdAt: Date
    var lastUsedAt: Date
}
```

### 5.5 Keyboard Extension (`KeyboardViewController`)

Responsibilities:
- Present minimal, clean dictation UI (record button, waveform, status)
- Manage dictation lifecycle (tap to start → speak → tap to stop → insert)
- Insert transcribed text via `textDocumentProxy.insertText()`
- Show real-time partial transcription
- Provide quick actions (clear, redo, language switch)

UI States:
1. **Idle** - Shows microphone button + last transcription preview
2. **Recording** - Animated waveform + "Listening..." + partial text
3. **Processing** - Spinner + "Transcribing..."
4. **Done** - Text inserted, ready for next dictation

### 5.6 Host App (`WhispidikApp`)

Responsibilities:
- Onboarding flow (enable keyboard in Settings, grant Full Access)
- Settings (language, model size, formatting preferences)
- Vocabulary manager (view, add, edit, delete learned words)
- Transcription history (optional)
- Model download manager

## 6. Data Flow

```
User speaks
    │
    ▼
AVAudioEngine captures PCM audio (16kHz, mono)
    │
    ▼
WhisperKit transcribes audio → raw text
    │
    ▼
TextProcessor pipeline:
    │── PunctuationEngine → adds . , ? !
    │── CapitalizationEngine → proper casing
    │── StructureFormatter → paragraphs, lists
    │── VocabularyCorrector → user dictionary fixes
    │
    ▼
Final formatted text
    │
    ▼
textDocumentProxy.insertText(formattedText)
    │
    ▼
Text appears in active app (WhatsApp, Mail, etc.)
```

## 7. iOS Keyboard Extension Constraints

| Constraint | Impact | Mitigation |
|---|---|---|
| 75MB memory limit (extension) | WhisperKit models can be large | Use appropriate model size per device |
| No network without Full Access | Need Full Access for model downloads | Download models in host app, share via App Group |
| Limited background execution | Can't process indefinitely | Optimize for quick transcription cycles |
| Sandboxed filesystem | Can't access app files directly | Use App Groups for shared container |
| Must request Full Access | Users must manually enable | Clear onboarding instructions |

## 8. File Structure

```
whispidik/
├── src/
│   ├── app/                          # Host App target
│   │   ├── WhispidikApp.swift        # App entry point
│   │   ├── Views/
│   │   │   ├── OnboardingView.swift
│   │   │   ├── SettingsView.swift
│   │   │   ├── VocabularyView.swift
│   │   │   └── ModelManagerView.swift
│   │   └── Info.plist
│   │
│   ├── keyboard-extension/           # Keyboard Extension target
│   │   ├── KeyboardViewController.swift
│   │   ├── Views/
│   │   │   ├── DictationView.swift
│   │   │   ├── WaveformView.swift
│   │   │   └── KeyboardToolbar.swift
│   │   └── Info.plist
│   │
│   ├── core/                         # Shared Framework
│   │   ├── speech/
│   │   │   ├── AudioCaptureEngine.swift
│   │   │   ├── SpeechRecognitionService.swift
│   │   │   └── WhisperKitManager.swift
│   │   ├── text-processing/
│   │   │   ├── TextProcessor.swift
│   │   │   ├── PunctuationEngine.swift
│   │   │   ├── CapitalizationEngine.swift
│   │   │   ├── StructureFormatter.swift
│   │   │   └── VocabularyCorrector.swift
│   │   ├── vocabulary/
│   │   │   ├── VocabularyStore.swift
│   │   │   ├── VocabularyEntry.swift
│   │   │   └── VocabularyLearner.swift
│   │   └── models/
│   │       ├── TranscriptionResult.swift
│   │       ├── AppSettings.swift
│   │       └── AudioState.swift
│   │
│   ├── services/
│   │   ├── ModelDownloadService.swift
│   │   └── SharedContainerService.swift
│   │
│   └── utils/
│       ├── AudioFormatConverter.swift
│       ├── DeviceCapability.swift
│       └── Logger.swift
│
├── tests/
│   ├── unit/
│   │   ├── TextProcessorTests.swift
│   │   ├── PunctuationEngineTests.swift
│   │   ├── VocabularyStoreTests.swift
│   │   └── AudioFormatConverterTests.swift
│   └── integration/
│       └── SpeechPipelineTests.swift
│
├── config/
│   ├── Whispidik.xcodeproj/
│   ├── project.yml                   # XcodeGen project definition
│   └── Whispidik.entitlements
│
├── docs/
│   └── ARCHITECTURE.md               # This file
│
└── scripts/
    └── setup.sh                      # Dev environment setup
```

## 9. Dependencies

| Package | Version | Purpose |
|---|---|---|
| [WhisperKit](https://github.com/argmaxinc/WhisperKit) | latest | On-device speech-to-text via CoreML |

No other external dependencies. Keep it minimal.

## 10. Build Targets

| Target | Type | Bundle ID |
|---|---|---|
| Whispidik | iOS App | com.whispidik.app |
| WhispidikKeyboard | Keyboard Extension | com.whispidik.app.keyboard |
| WhispidikCore | Framework | com.whispidik.core |

## 11. Privacy & Security

- All audio processing happens on-device
- No audio data is transmitted to any server
- Vocabulary data stays in the App Group sandbox
- No analytics or tracking
- Full Access is required ONLY for microphone access within the keyboard extension
