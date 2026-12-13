# Aura — AI Nutrition & Fitness Ecosystem

<p align="center">
  <img src="docs/images/aura-logo.png" width="180" alt="Aura logo: a coral letter A formed by a flame and a leaf" />
</p>

<p align="center">
  <strong>The Intelligent Nutrition, Calorie & Workout Ecosystem Powered by Dual-Engine AI & Aura Athletics Sportswear</strong>
</p>

<p align="center">
  <a href="https://flutter.dev/"><img src="https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white" alt="Flutter" /></a>
  <a href="https://react.dev/"><img src="https://img.shields.io/badge/React-19.x-61DAFB?logo=react&logoColor=black" alt="React" /></a>
  <a href="https://vite.dev/"><img src="https://img.shields.io/badge/Vite-8.x-646CFF?logo=vite&logoColor=white" alt="Vite" /></a>
  <a href="https://tailwindcss.com/"><img src="https://img.shields.io/badge/TailwindCSS-4.x-06B6D4?logo=tailwindcss&logoColor=white" alt="Tailwind" /></a>
  <a href="https://nodejs.org/"><img src="https://img.shields.io/badge/Node.js-18%2B-339933?logo=node.js&logoColor=white" alt="Node.js" /></a>
  <a href="https://www.typescriptlang.org/"><img src="https://img.shields.io/badge/TypeScript-5.7-3178C6?logo=typescript&logoColor=white" alt="TypeScript" /></a>
  <a href="https://www.prisma.io/"><img src="https://img.shields.io/badge/Prisma-7.x-2D3748?logo=prisma&logoColor=white" alt="Prisma" /></a>
  <a href="https://deepmind.google/technologies/gemini/"><img src="https://img.shields.io/badge/AI-Google_Gemini-4285F4?logo=google&logoColor=white" alt="Gemini" /></a>
  <a href="https://ollama.com/"><img src="https://img.shields.io/badge/Local_AI-Ollama-FF6F61" alt="Ollama" /></a>
  <a href="https://www.revenuecat.com/"><img src="https://img.shields.io/badge/IAP-RevenueCat-E53935" alt="RevenueCat" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-green.svg" alt="License: MIT" /></a>
</p>

<p align="center">
  <img src="docs/images/feature-graphic.png" width="820" alt="Aura: AI food scans, macros and workouts in one app" />
</p>

---

## 📱 Screenshots

| Today | Meals | Live workout | Progress |
| :---: | :---: | :---: | :---: |
| <img src="docs/images/today.png" width="200" alt="Today screen with calories left and macros" /> | <img src="docs/images/meals.png" width="200" alt="List of today's meals" /> | <img src="docs/images/workout.png" width="200" alt="Live workout set logger" /> | <img src="docs/images/progress.png" width="200" alt="Weekly calorie chart" /> |

---

## 🆕 What's New in 1.1.0

- **New look**: a calm, dark design with a coral accent across the mobile app, plus a new logo, app icon and dark launch screen.
- **Simpler screens**: redesigned Today, Train, Progress and Profile tabs with smoother motion.
- **Free daily limits**: free users get 3 AI food scans and 3 AI Coach messages a day, resetting at local midnight.
- **Updated paywall**: prices come from the store, the yearly plan is highlighted, and it opens when a limit is reached, never on launch.
- **Share cards**: share a scan result or your weekly progress as an image.
- **Readability fixes**: leftover light boxes and hard-to-read text were replaced with theme colours.
- **Android build**: Gradle 9.3.1, Android Gradle Plugin 9.1.1 and compile SDK 37.

---

## 📖 Overview

**Aura** is a state-of-the-art, full-stack nutrition, fitness, and athletic lifestyle ecosystem designed to make daily calorie, macro, and workout tracking effortless, precise, and personalized. Combining the analytical intelligence of **Google Gemini** with the privacy and offline reliability of **on-device Ollama Vision**, Aura recognizes complex meals (with rich regional & Egyptian cuisine understanding), scans product barcodes, transcribes voice meal logs, tracks hydration, and builds adaptive workout splits tailored to any schedule.

Complementing the digital coaching app is **Aura Athletics**, the official bio-mechanical sportswear and activewear brand featuring embedded NFC smart tags that sync physical garments directly with workout routines in the Aura mobile application.

---

## 🏛️ System Architecture

```
   ┌──────────────────────────────┐              ┌──────────────────────────────┐
   │    Flutter Mobile Client     │              │    Aura Athletics Web App    │
   │  (Android / iOS / Tablets)   │              │   (React 19 + Vite + Tailwind)│
   └──────────────┬───────────────┘              └──────────────┬───────────────┘
                  │                                             │
                  │ (HTTPS / REST)                              │ (E-Commerce & Sync)
                  │ Bearer JWT                                  │ Multi-Currency / i18n
                  ▼                                             ▼
   ┌────────────────────────────────────────────────────────────────────────────┐
   │                      Express API Gateway v2 (/api/v1)                      │
   │            (JWT Auth · Social OAuth · Rate Limiting · Winston Logs)        │
   └──────┬───────────────────────┬──────────────────────────────┬──────────────┘
          │                       │                              │
    (Prisma ORM)          (Cloud AI Pipeline)            (Local Edge Inference)
          │                       │                              │
          ▼                       ▼                              ▼
 ┌──────────────────┐    ┌──────────────────┐           ┌──────────────────┐
 │    PostgreSQL    │    │  Google Gemini / │           │   Local Ollama   │
 │ (Users, Meals,   │    │ Open Food Facts  │           │ (llava / llama3) │
 │ Water, Workouts) │    └──────────────────┘           └──────────────────┘
 └──────────────────┘
```

---

## ✨ Key Features & Capabilities

### 🥗 1. Dual-Engine Nutrition Intelligence
- **Cloud Gemini**: Snap or type any meal. Delivers rapid itemized ingredient breakdowns, gram estimation, and macro decomposition. Includes strict non-food detection (guards against selfies, non-food objects, and pets).
- **Egyptian & Regional Food Database**: Specially tuned for regional recipes (Koshary, Hawawshi, Molokhia, Shawarma, Ful, Taameya) alongside standard international items.
- **Local On-Device Ollama Inference**: Private offline photo scanning via Ollama (`llava`, `llama3.2-vision`) with automated fallbacks.
- **Smart Barcode Scanner**: High-speed real-time camera scanning (`mobile_scanner`) with torch toggle and camera flip, querying **Open Food Facts** with persistent caching and offline AI estimate fallbacks.
- **Microphone Voice Meal Logging**: Instant Arabic and English voice transcription (`speech_to_text`) that feeds directly into the AI nutrition analyzer.

### 🏋️ 2. Adaptive Workout Hub & Plan Builder
- **Material 3 Guided Wizard**: A sleek 4-step wizard (Fitness Goal, Equipment, Days per Week, and AI Routine Review) adapted cleanly to any phone aspect ratio without vertical overflow.
- **Direct 1-Tap Split Switcher**: Change training plans instantly at any time without needing to chat with the AI coach. Choose from proven splits:
  - **3-Day**: Full Body A/B/C, Classic PPL (1×)
  - **4-Day**: Upper / Lower Split, Bro Split (4-Day)
  - **5-Day**: Upper / Lower / PPL Hybrid, Bro Split (5-Day)
  - **6-Day**: PPL 2× (Classic), Arnold Split
- **Live In-Session Tracker**: Inline logger for sets, reps, weight, and RPE with tags for *Warm-up, Working, Top, and Back-off* sets.
- **Instant Coach Notes**: Dynamic contextual workout tips generated instantaneously without slow gateway stalls.
- **Calendar & Streak Tracking**: Weekly completion heatmaps, streak counters, rest day scheduling, and missed session recovery.

### 💧 3. Hydration & Weight Analytics
- **Water Tracker**: Quick-log buttons (+250ml, +500ml) with custom bottle sizes, daily target progress, and hourly hydration breakdown.
- **Body Weight Tracker**: Weight history graphs (`fl_chart`), delta calculations, target timeline projection, and 7/30/90/365-day moving averages.

### 🔐 4. Enterprise Security & Offline Durability
- **Triple-Method Authentication**: Secure Email/Password, **Sign in with Google**, and **Sign in with Apple** (iOS).
- **Encrypted Keystore Persistence**: Tokens are securely preserved via Android Keystore and iOS Keychain with ProGuard `-keep` rules to prevent sudden logout on release builds.
- **Robust 401 Interceptors**: Selective authentication handling that prevents erroneous session wipes.

### 💎 5. Premium Monetization & AdMob
- **RevenueCat Paywall**: Native in-app subscriptions with a custom dark paywall (`CustomPaywallSheet`). Verifies entitlements server-side.
- **Free-Tier Limits**: 3 AI food scans and 3 AI Coach messages a day, plus a daily AI call cap for every account. All limits are configurable through environment variables.
- **Google AdMob Banners**: Non-intrusive banner ads for free-tier users, automatically dismissed for Premium subscribers.

### 🌍 6. Internationalization & Design System
- **Arabic & English Support**: Dynamic RTL layout adaptation with cultural context. Type is set in **Inter** and **Sora**.
- **Calm Aura Palette (mobile)**: defined in `mobile/lib/core/theme/app_colors.dart`:
  - Background: `#100E0D`
  - Cards: `#1A1715`
  - Surfaces / Elevated: `#221E1B`
  - Borders: `#2A2522`
  - Primary text: `#F4EFEA`
  - Primary Accent: `#FF8A5B` (Aura Coral)
  - Macros: protein `#7FB7FF`, carbs `#FFC857`, fats `#E58FB5`
- **Web Palette**: the Aura Athletics site keeps its own dark emerald theme (`web/src/index.css`).

### ⚡ 7. Aura Athletics — Connected Sportswear Web Platform (`web/`)
- **Engineered Apparel Lineup**:
  - *Apex Performance Compression Top*: Localized thoracic compression & laser-cut spinal cooling.
  - *Sculpt & Define High-Waisted Leggings*: 100% squat-proof seamless contouring with hidden waistband pocket.
  - *Phantom 2-in-1 Training Shorts 7"*: Anti-groin-chafe compression liner with no-bounce phone pouch.
  - *Relentless Heavyweight Oversized Hoodie*: 460 GSM organic French Terry pump cover.
  - *Titan-Grip Silicone Lifting Straps*: 450 kg tensile rating with 5mm neoprene cushioning.
  - *ThermoMatte™ Insulated Steel Shaker*: Double-wall vacuum 800ml shaker keeping ice cold for 24h.
- **Connected Activewear**: Embedded NFC tags on garments pair with the Aura App to launch workouts and unlock 3 months of Aura Premium.
- **Interactive Sizing & Advisor**: Bio-mechanical size advisor based on height, weight, and preferred fit style.
- **E-Commerce Drawer & Checkout**: Free-shipping progress meter ($75 / 1500 EGP), coupon validation engine (`AURA10`, `FITNESS20`), and mock checkout for Card, Apple Pay, and Cash on Delivery.

---

## 📂 Repository Structure

```
Aura/
├── backend/                              # 🛠️ Node.js / Express REST API (v2.0.0)
│   ├── prisma/
│   │   ├── schema.prisma                 # PostgreSQL database models
│   │   └── seed.ts                       # Egyptian & international food database
│   ├── src/
│   │   ├── app.ts                        # Express entry point & middleware
│   │   ├── routes/                       # API endpoint registries
│   │   ├── controllers/                  # Domain business logic (meals, workouts, users)
│   │   └── middleware/                   # JWT auth, rate limits, validators
│   ├── Dockerfile                        # Multi-stage production container
│   ├── docker-compose.yml                # API + PostgreSQL + Redis stack
│   └── package.json
│
├── mobile/                               # 📱 Flutter Application
│   ├── android/                          # Android Native Config & ProGuard
│   ├── ios/                              # iOS Xcode Project & Capabilities
│   ├── assets/                           # Brand emblems, audio, icons
│   ├── lib/
│   │   ├── main.dart                     # App initialization & MultiBlocProvider
│   │   ├── core/                         # Network client, AppTheme, AppColors tokens
│   │   └── features/                     # Auth, Premium, Meals, Workouts, Profile
│   └── pubspec.yaml
│
└── web/                                  # ⚡ Aura Athletics Sportswear Web Platform
    ├── public/
    │   └── aura_logo.png                 # Official Aura brand emblem
    ├── src/
    │   ├── components/                   # Navbar, Hero, CategoryFilter, ProductCard,
    │   │                                 # ProductModal, CartDrawer, SizeAdvisorModal,
    │   │                                 # CheckoutModal, TechFeatures, Lookbook, Footer
    │   ├── context/
    │   │   └── StoreContext.tsx          # Cart, wishlist, i18n, currency, coupons state
    │   ├── data/
    │   │   ├── products.ts               # Activewear catalog with tech specs & photos
    │   │   └── translations.ts           # Comprehensive English & Arabic translations
    │   ├── types/                        # Product, CartItem, Language, Currency types
    │   ├── App.tsx                       # Single-page e-commerce layout
    │   └── index.css                     # Tailwind v4 & Aura App design tokens
    ├── package.json
    └── vite.config.ts                    # Vite + React + Tailwind v4 config
```

---

## 🚀 Quick Start Guide

### Prerequisites
- **Node.js**: v18+ & npm v9+
- **Flutter SDK**: v3.22+
- **PostgreSQL**: v14+ (or Docker)
- **Redis**: v7+ (for rate limiting)
- **Gemini API Key**: from [Google AI Studio](https://aistudio.google.com/)

---

### 1. Backend Setup

```bash
# Navigate to backend
cd backend

# Install dependencies
npm install

# Configure environment variables
cp .env.example .env
# Edit .env with your DATABASE_URL, GEMINI_API_KEY, and JWT_SECRET

# Run Prisma migrations & seed database
npx prisma migrate dev
npx prisma db seed

# Start development server
npm run dev
```

*The API will be available at `http://localhost:5000/api/v1`.*

#### Running with Docker:
```bash
cd backend
docker-compose up -d --build
```

---

### 2. Mobile App Setup

```bash
# Navigate to mobile directory
cd mobile

# Fetch Flutter dependencies
flutter pub get

# Run on connected device or emulator (Debug)
flutter run

# Build release Android App Bundle (AAB) for Google Play
flutter build appbundle --release

# Build standalone release APK
flutter build apk --release
```

---

### 3. Aura Athletics Web Platform Setup

```bash
# Navigate to web directory
cd web

# Install dependencies
npm install

# Start local development server
npm run dev
# Live at http://localhost:5173/

# Build for production
npm run build

# Preview production build locally
npm run preview
```

---

## 📡 Core API Reference (`/api/v1`)

| Method | Endpoint | Description |
| :--- | :--- | :--- |
| `POST` | `/users/register` | Register with email & password |
| `POST` | `/users/login` | Log in and receive JWT token |
| `POST` | `/users/google` | Verify Google ID token & sign in |
| `POST` | `/users/apple` | Verify Apple identity token & sign in |
| `GET` | `/users/profile` | Retrieve user profile & TDEE macro targets |
| `POST` | `/meals/analyze` | Multimodal meal analysis (Google Gemini) |
| `GET` | `/meals/usage` | Get today's AI usage and remaining free scans |
| `POST` | `/meals/scan-barcode` | Open Food Facts lookup with cached response |
| `POST` | `/meals/log-barcode` | Log scanned product directly into diary |
| `GET` | `/foods/search` | Search Egyptian & international food database |
| `GET` | `/workouts/routine` | Get active workout routine & today's session |
| `POST` | `/workouts/setup` | Set/switch routine split (days, splitType, name) |
| `POST` | `/workouts/session/log` | Record completed workout session & sets |
| `POST` | `/workouts/session/override`| Override today's session (e.g. skip/rest) |
| `GET` | `/water/today` | Fetch today's hydration total & logs |
| `POST` | `/water/log` | Log water intake in milliliters |
| `GET` | `/weight/history` | Get historical weigh-ins & analytics |
| `POST` | `/weight/log` | Record a new body weight measurement |

---

## 🔐 Environment Variables (`backend/.env`)

```env
PORT=5000
NODE_ENV=development
DATABASE_URL="postgresql://user:password@localhost:5432/aura_db?schema=public"
REDIS_URL="redis://localhost:6379"

JWT_SECRET="your_secure_jwt_secret"
JWT_EXPIRES_IN="30d"

GEMINI_API_KEY="AIzaSy..."
OLLAMA_BASE_URL="http://127.0.0.1:11434"

# Optional daily AI limits (defaults shown)
FREE_DAILY_SCANS=3
FREE_DAILY_COACH_MESSAGES=3
DAILY_AI_CALL_CAP=100

REVENUECAT_WEBHOOK_SECRET="your_webhook_secret"
GOOGLE_CLIENT_ID="your_google_client_id"
APPLE_CLIENT_ID="your_apple_client_id"
```

---

## 📄 License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.
