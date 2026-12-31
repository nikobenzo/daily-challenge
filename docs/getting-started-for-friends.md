# Daily Challenge for Mac: getting started

Daily Challenge lives in your Mac's menu bar and tracks your five daily habits. The standard five are 4 litres of water, a 45-minute workout, a 45-minute walk, a clean diet and 10 pages of Bible reading, and you can make them your own (step 5). It needs a Mac running macOS 14 or later.

> **Note for whoever shares this guide:** send the notarized `build/DailyChallenge.zip` made by `bash scripts/build-proof.sh` (not an `--adhoc` build). The steps below assume that build.

## 1. Download

Open the link Niko sent you and download `DailyChallenge.zip`. [Screenshot: Safari download arrow with the zip]

## 2. Install

In Downloads, double-click the zip. A **Daily Challenge** app appears. Drag it into your **Applications** folder. [Screenshot: dragging the app onto Applications]

## 3. Open it

Double-click **Daily Challenge** in Applications. Your Mac says it was downloaded from the internet and names the developer. Click **Open**. [Screenshot: the "downloaded from the internet" dialog]

A small jug icon appears at the top right of your screen, next to the clock; it fills as you log the day's water. There is no Dock icon; that is normal. A **Welcome to Daily Challenge** window opens too: it shows where the jug is and the four steps below, and ticks each one off as you go. If you close it, it comes back the next time the app opens, until your challenge has started.

![Welcome window](screenshots/onboarding/welcome-light.png)

## 4. Create your account

1. In the welcome window, click **Create an account** (or click the jug, then **Create an account**). The app opens under the jug.
2. Enter your email, choose a password (at least 10 characters, including a letter and a number) and type it again. Click **Create account**.
3. Check your email for a message from Daily Challenge with a code. Type the code into the app and click **Verify**. If it hasn't arrived after a minute, check your spam folder, then click **Resend**.

You are now signed in. Use the same email and password if you install the app on another Mac.

![Create account screen](screenshots/sign-up/auth-create-account-light.png)
![Code entry screen](screenshots/sign-up/auth-confirm-code-light.png)

## 5. Start your challenge

If the welcome window is still open, it now says **Choose your start date**; click it, or click the jug. Pick your start date (today is fine). Check the **Time zone**: it starts as your Mac's, and each challenge day runs midnight to midnight there. To change it, click it and type your city. You can't change the start date or time zone later, so pick the place you'll mostly be. Then click **Start challenge**.

The setup screen also shows **Your daily five**: the standard five, ready to accept as they are. To make them your own first, click a row. You can rename the two activities, the reading and the diet (a preset such as yoga, Pilates, stretching or audiobook, or your own words), add an amount, unit and icon, and set your own water goal (1 to 5 litres) and glass size. The 75 days, and the rule that every goal has to be met for a day to count, stay the same. You can change your goals later too: click **Me**, then **Daily goals**. A change applies from today, and earlier days keep the goals they had.

![Setup screen](screenshots/time-zone/setup-new-york-light.png)

You will see the water jug and your five daily items. [Screenshot: Today tab] The welcome window celebrates with confetti, then closes by itself; it does not come back.

![Welcome window after starting](screenshots/onboarding/welcome-done-light-celebration.png)

## 6. Optional, recommended

Click **Me**:

- Turn on **Launch at login on this Mac** so the app is always there.
- Turn on **Water reminders on this Mac** if you want nudges, and click **Allow** when your Mac asks about notifications.

[Screenshot: Me tab]

## Updates

You only install by hand once. Daily Challenge checks for new versions once a day. When there is one, a **Software Update** window appears: click **Install Update**, and the app replaces itself and reopens. Your account, history and settings stay as they are. You can also check at any time: click the jug, then **Me**, and at the bottom, next to the version number, click the round **Check for updates** key. If a new version was found while you were busy, that row says so; click **Install**.

If you installed a copy before automatic updates were added (version 0.2.0 or earlier), install the new download from Niko once in the same way as above, replacing the old app; after that, updates arrive by themselves.

## Every day

Click the jug, press **+ 450 ml** for each glass (the key shows your own glass size if you changed it), and press your activities, diet and reading as you do them. All five done means the day counts. Miss one and the streak restarts. To fix a day you forgot to log, click **Journey**, then **Calendar**, pick the day and click **Edit**. You can also add **extras**, up to ten personal items that never affect your streak. Choose how often an extra appears: once, every day, on weekdays, on days you choose or every few days.

## Forgot your password?

Click the jug, then **Forgot password?**. Enter your email and click **Send code**. Type the code from the email, choose a new password, and click **Save and sign in**.

## If something goes wrong

Send Niko a screenshot. You never need to change any security settings.

## If you were given a development build

Niko may occasionally send a test copy that is not notarized. Your Mac will then say it "could not verify" Daily Challenge: click **Done**, open **System Settings → Privacy & Security**, scroll to **Security**, click **Open Anyway** next to Daily Challenge, enter your Mac password and click **Open** (within an hour of the first attempt, and again after each such copy). If **Launch at login** says "Requires approval", allow Daily Challenge in **System Settings → General → Login Items**. Never turn off Gatekeeper or run Terminal commands to get around this; ask Niko for the regular download instead.
