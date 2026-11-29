# incident Server Engine License, version 1.0

Copyright 2026 The incident authors. All rights reserved.

## 1. Scope

This licence covers the incident server engine as released in compiled form
by The incident authors (the "Licensors"): the release binaries (for example
`server-macos-arm64`, `server-linux-x64`, `server-linux-arm64`), the
container image `ghcr.io/hemandroid/incident-server`, and any documentation
shipped with them (together, the "Engine"). The SDKs, CLI and documentation
in the public repository are licensed separately under the Apache License
2.0 and are not covered by this licence.

"You" means the person or organisation that installs or runs the Engine.

## 2. Grant

Subject to the terms below, the Licensors grant you a free, worldwide,
non-exclusive, non-transferable, revocable licence to install and run the
Engine, including for commercial purposes, to process crash reports from
your own organisation's applications, on infrastructure that you own or
control.

You may make copies of the Engine only as needed for that use, including
backups and deployment across your own environments.

## 3. Restrictions

You must not:

1. reverse engineer, decompile or disassemble the Engine, or attempt to
   derive its source code, except to the extent that applicable law
   expressly permits this despite this restriction;
2. distribute, sell, resell, rent, lease, lend or sublicense the Engine, or
   give copies of it to third parties;
3. offer the Engine, or its functionality, to third parties as a hosted or
   managed service;
4. remove, alter or obscure any copyright, licence or other notices in the
   Engine;
5. use the Engine, or knowledge gained from it, to build or help build a
   product or service that competes with the Engine.

All rights not expressly granted are reserved by the Licensors.

## 4. Your data and your services

The Engine runs on your infrastructure. The Licensors do not receive your
crash reports, symbols, source code or other data processed by the Engine.

You choose and configure the third-party services the Engine connects to
(for example Jira, Slack or an AI provider) and supply your own credentials.
Your use of those services is governed by your agreements with their
providers, and you are responsible for what data you send to them.

## 5. Third-party components

The Engine includes third-party software, such as the Dart runtime
(BSD-3-Clause) and, in the container image, Breakpad's `minidump_stackwalk`
(BSD-3-Clause). Each third-party component remains under its own licence.
Nothing in this licence limits your rights under those licences, and those
licences prevail for their components.

## 6. Updates

The Licensors have no obligation to provide updates, support or
maintenance. Each new version of the Engine is governed by the licence that
accompanies it.

## 7. No warranty

THE ENGINE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING ANY WARRANTY OF MERCHANTABILITY, FITNESS FOR A PARTICULAR
PURPOSE, TITLE OR NON-INFRINGEMENT. You use the Engine at your own risk.

## 8. Limitation of liability

TO THE MAXIMUM EXTENT PERMITTED BY APPLICABLE LAW, THE LICENSORS ARE NOT
LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, CONSEQUENTIAL OR
EXEMPLARY DAMAGES, OR FOR ANY LOSS OF DATA, PROFITS, REVENUE OR BUSINESS,
ARISING OUT OF OR IN CONNECTION WITH THE ENGINE OR THIS LICENCE, HOWEVER
CAUSED AND UNDER ANY THEORY OF LIABILITY, EVEN IF ADVISED OF THE POSSIBILITY
OF SUCH DAMAGES.

## 9. Termination

This licence ends automatically if you breach any of its terms. On
termination you must stop using the Engine and delete all copies in your
possession or control. Sections 3, 7, 8, 9 and 10 survive termination.

## 10. Governing law

This licence is governed by the laws of India. The courts of competent
jurisdiction in India have exclusive jurisdiction over any dispute arising
out of or in connection with it.

## 11. Entire licence

This document is the entire licence for the Engine. If any provision is held
unenforceable, it is enforced to the maximum extent possible and the rest of
the licence remains in effect.
