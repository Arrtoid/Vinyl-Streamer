<div align="center">

<img src="https://raw.githubusercontent.com/Arrtoid/Vinyl-Streamer/main/vinyl-icon.png" alt="Vinyl record with a tonearm on a purple background" width="160">

# Vinyl Streamer

**Stream your turntable to a link**

Put on a record, open the link and listen on any device in your home.

[Quick start](#quick-start) ·
[Installation](#installation) ·
[3D-printed box](#3d-printed-box) ·
[Settings](#settings) ·
[Home Assistant](#home-assistant) ·
[Troubleshooting](#troubleshooting) ·
[Update or uninstall](#update-or-uninstall) ·
[License](#license)

</div>

<p align="center">
<img src="https://raw.githubusercontent.com/Arrtoid/Vinyl-Streamer/main/vinyl-streamer-box.jpg" alt="Black 3D-printed box with a purple honeycomb front, next to a turntable" width="628">
</p>

<p align="center">
<img src="https://raw.githubusercontent.com/Arrtoid/Vinyl-Streamer/main/how-it-works.svg" alt="Your turntable plays to the Vinyl Streamer, which makes a link that you open in any player" width="628">
</p>

Vinyl Streamer is a small program for the Raspberry Pi Zero W. It takes the sound
from your turntable through a USB sound card and streams it as MP3 to a link on
your home network:

    http://<pi-ip>:8000/stream

Open the link in a web browser, in VLC or in anything else that can play an MP3
stream. No app or account is needed.

- **Starts by itself** when the Pi gets power.
- **Recovers by itself** if the sound card or the network disappears.
- **Good sound:** 320 kbit/s MP3 at 48 kHz by default.
- **Several listeners** can use the link at the same time.
- **Works with Home Assistant** and Music Assistant, if you use them.
  [Group your speakers](#play-on-several-speakers) and play the record on all of them.

## Quick start

Is your Pi Zero W already running Raspberry Pi OS Lite (32-bit)? Connect the
sound card and run this on the Pi:

```bash
wget -O install.sh https://raw.githubusercontent.com/Arrtoid/Vinyl-Streamer/main/install.sh
sudo bash install.sh
```

The script ends by showing your link. Open it and put on a record.

Starting with an empty SD card? Follow the steps below.

## Installation

You need a Raspberry Pi Zero W with its power supply, an SD card, a USB sound
card with a line input such as the Behringer UCA202, and 2.4 GHz Wi-Fi. A
turntable without a built-in preamp also needs a phono preamp.

This project is made for the Pi Zero W and has only been tested on that model.

### 1. Prepare the SD card

Write the card with [Raspberry Pi Imager](https://www.raspberrypi.com/software/).
Skip this step if Raspberry Pi OS Lite (32-bit) is already on it.

- **Device:** Raspberry Pi Zero (this includes the Zero W)
- **OS:** Raspberry Pi OS (other), then Raspberry Pi OS Lite (32-bit)
- **Customisation:** hostname `vinyl`, a user name and password of your own, your
  Wi-Fi, and SSH enabled

Put the card in the Pi, connect the sound card and power it on. The first start
takes a few minutes.

### 2. Install

Log in to the Pi from your computer, with your own user name:

```bash
ssh <user>@vinyl.local
```

Then download and run the installer on the Pi:

```bash
wget -O install.sh https://raw.githubusercontent.com/Arrtoid/Vinyl-Streamer/main/install.sh
sudo bash install.sh
```

The script compiles the program on the Pi and starts the service, which takes a
few minutes. It ends by showing the address of the stream and whether everything
works, and you see the same text every time you log in. It stops with a message
if another program already uses port 8000 or the sound card.

If `vinyl.local` is not found, use the IP address of the Pi, which your router
shows. Reserve that address for the Pi in the router, so that the address of the
stream does not change.

### 3. Play the stream

Open the address that the script printed on any device on your home network:

    http://<pi-ip>:8000/stream

- **Phone or computer:** open the link in a web browser.
- **VLC:** choose **Media > Open Network Stream** and paste the link.
- **Radio apps and network players:** add the link as a station, if yours lets you
  add your own address.
- **Music Assistant:** see [Home Assistant](#home-assistant).

The stream has no password. Keep it on your home network and do not open port
8000 to the internet.

## 3D-printed box

There is a 3D-printed box that fits the UCA202 and the Pi Zero W. The files and
the parts list are on:

- [Printables](https://www.printables.com/model/1862032-vinyl-streamer-box-for-music-assistant-sonos)
- [MakerWorld](https://makerworld.com/models/3380485)

## Settings

This opens a menu that shows whether everything works, and lets you change
bitrate, volume, sound card and record detection level:

```bash
sudo vinyl-setup
```

The settings are stored in `/etc/vinylstream.conf`.

If records sound quieter than your other music, raise the volume by up to 12 dB.
Too much makes loud passages distort, so go up one step at a time and check
**Distortion** in the menu while a loud record plays.

## Home Assistant

This part is optional. The stream works without it.

With Home Assistant and Music Assistant, you can play your records on a
[group of speakers](#play-on-several-speakers), and they can start by themselves
when you put on a record. That includes Sonos speakers, which this project was
first made for.

The integration sets up everything: sensors that show whether a record is playing,
a dashboard card, an automation where you only choose the speaker, and the radio
station **Vinyl** in Music Assistant.

<p align="center">
<img src="https://raw.githubusercontent.com/Arrtoid/Vinyl-Streamer/main/home-assistant-card.png" alt="Dashboard card with a spinning record, the text Playing, and the status of the sound card and listeners" width="500">
</p>

### Install the integration

You need [HACS](https://hacs.xyz) and Home Assistant 2026.3 or later.

1. In HACS, open the menu with three dots, choose **Custom repositories**, paste
   `https://github.com/Arrtoid/Vinyl-Streamer` and choose the type
   **Integration**.
2. Search for **Vinyl Streamer** in HACS, download it and restart Home Assistant.
3. Open **Settings > Devices & services**. If your Vinyl Streamer is listed under
   **Discovered**, choose **Add** and you are done.
4. If not, choose **Add integration** and **Vinyl Streamer**. Then either search
   the network or enter the IP address of the Pi.

The Pi can only be found automatically if it has the latest version of
[install.sh](#update-or-uninstall) and is on the same network as Home Assistant.
Entering the IP address always works.

The radio station needs Music Assistant 2.9 or later and its integration in Home
Assistant. It is added once. If you already have a station for the stream, yours is
kept and no new one is added.

Did you add the sensors by hand before? [Remove them first](#switch-from-the-manual-setup).

### Add the dashboard card

Edit your dashboard, add a card and search for **Vinyl Streamer**. The record
spins while music is playing, and the card tells you if the sound card or the
connection is missing. If the card is not in the list, reload the page.

### Play on several speakers

Music Assistant can group speakers, so that the record plays on all of them in sync.

1. In Music Assistant, open **Settings > Players** and choose **Add group player**.
2. Name the group `Vinyl`, tick the speakers and choose **Create**.
3. Play the station **Vinyl** on the group, or choose the group in the automation
   below.

Music Assistant only lets you group speakers that can play in sync with each other,
such as several Sonos speakers. To group speakers just for now, use the group button
in the player bar instead.

### Start and stop the speakers automatically

This needs the Music Assistant integration in Home Assistant. The speakers start
a few seconds after the music and stop after about 5 minutes of silence, which
leaves time to turn the record over.

1. In Home Assistant, open **Settings > Automations & scenes > Blueprints** and
   choose **Turntable to speakers**.
2. Choose your speaker or [group](#play-on-several-speakers) and save.

A record takes over if the speakers are playing something else. If noise starts
the speakers, or quiet music does not, adjust the record detection level with
`sudo vinyl-setup`.

### Add the station by hand

The integration adds the station with name and icon. To do it yourself instead:

1. In Music Assistant, open Radio, add a station by URL and enter
   `http://<pi-ip>:8000/stream`.
2. For the icon, open the station, open the menu with three dots at the top right
   and choose **Edit radio station**.
3. Paste this address in the image field and save:

       https://raw.githubusercontent.com/Arrtoid/Vinyl-Streamer/main/vinyl-icon.png

You are welcome to use the icon for your own station, under the same noncommercial
[license](LICENSE) as the rest of the repository.

### Switch from the manual setup

If the sensors are already in `configuration.yaml`, remove them before you add the
integration. The new sensors then get the same names, so your cards and
automations keep working.

1. Remove the Vinyl Streamer entry under `rest:` from `configuration.yaml` and
   restart Home Assistant.
2. Open **Settings > Devices & services > Entities**, search for `vinyl` and
   delete the three old sensors.
3. Add the integration as above.

Keep your old automation or use the new one, but not both.

### Set it up without HACS

Everything can also be added by hand.

<details>
<summary>Show the manual setup</summary>

#### Sensors

`http://<pi-ip>:8000/status` returns:

    {"playing":true,"sound_card":true,"listeners":1,"level_db":-21.4,"clipping":false}

`playing` turns true after about 3 seconds of music and false after about 30
seconds without. Clicks and the run-out groove do not count as music. It works
even when nobody is listening to the stream. `clipping` is true when the sound is
too loud and distorts.

Add the sensors to `configuration.yaml`, replace `<pi-ip>` and restart Home
Assistant. If the file already has a `rest:` section, add the entry to that list
instead.

<details>
<summary>Show the sensors</summary>

```yaml
rest:
  - resource: http://<pi-ip>:8000/status
    scan_interval: 5
    binary_sensor:
      - name: Vinyl playing
        unique_id: vinyl_playing
        value_template: "{{ value_json.playing }}"
        device_class: running
      - name: Vinyl sound card
        unique_id: vinyl_sound_card
        value_template: "{{ value_json.sound_card }}"
        device_class: connectivity
    sensor:
      - name: Vinyl listeners
        unique_id: vinyl_listeners
        value_template: "{{ value_json.listeners }}"
```

</details>

#### Dashboard card

The card in [home-assistant-card.yaml](home-assistant-card.yaml) looks the same
and needs no add-ons.

1. Open [the file](https://raw.githubusercontent.com/Arrtoid/Vinyl-Streamer/main/home-assistant-card.yaml)
   and copy all of it. It is long because the pictures are inside it.
2. Edit your dashboard, add a card and choose **Manual**.
3. Replace the text there with what you copied, and save.

Prefer a plain list? Paste this code instead.

<details>
<summary>Show the simple card</summary>

```yaml
type: entities
title: Turntable
entities:
  - binary_sensor.vinyl_playing
  - binary_sensor.vinyl_sound_card
  - sensor.vinyl_listeners
```

</details>

#### Automation

1. To play on several speakers, [make a group](#play-on-several-speakers) named
   `Vinyl`. With one speaker, use that player instead.
2. Find the player's entity in Home Assistant under the Music Assistant
   integration. The example uses `media_player.vinyl`.
3. Create an automation, choose **Edit in YAML**, paste the code below and
   replace `<pi-ip>` and, if needed, the player.

<details>
<summary>Show the automation</summary>

```yaml
alias: Turntable to speakers
mode: queued
triggers:
  - trigger: state
    entity_id: binary_sensor.vinyl_playing
    from: "off"
    to: "on"
    id: start
  - trigger: state
    entity_id: binary_sensor.vinyl_playing
    to: "off"
    for: "00:04:30"
    id: stop
actions:
  - choose:
      - conditions:
          - condition: trigger
            id: start
          - condition: numeric_state
            entity_id: sensor.vinyl_listeners
            below: 1
        sequence:
          - action: music_assistant.play_media
            target:
              entity_id: media_player.vinyl
            data:
              media_id: http://<pi-ip>:8000/stream
              media_type: radio
              enqueue: replace
      - conditions:
          - condition: trigger
            id: stop
          - condition: numeric_state
            entity_id: sensor.vinyl_listeners
            above: 0
        sequence:
          - action: media_player.media_stop
            target:
              entity_id: media_player.vinyl
```

</details>

</details>

## Troubleshooting

<details>
<summary>Show help for common problems</summary>

See whether the program is running, and its latest messages:

```bash
systemctl status vinylstream
journalctl -u vinylstream -n 20
```

- **The link does not open:** check that your device is on the same network as the
  Pi and that the address is still right. Logging in to the Pi shows the link.
- **Sound card not found:** check the USB cable. The program finds the card by
  itself when it is back.
- **Distorted sound:** choose a lower volume with `sudo vinyl-setup`. If it is
  already at 0 dB, the signal from the turntable or preamp is too strong.
- **Choppy sound:** choose a lower bitrate with `sudo vinyl-setup`.

</details>

## Update or uninstall

To update the Pi, run the two [installation commands](#quick-start) again. Your settings
are kept.

<details>
<summary>Show how to uninstall</summary>

```bash
sudo systemctl disable --now vinylstream
sudo rm -f /etc/systemd/system/vinylstream.service /etc/vinylstream.conf \
    /etc/avahi/services/vinylstream.service \
    /etc/update-motd.d/50-vinylstream /usr/local/bin/vinylstream \
    /usr/local/bin/vinyl-setup
sudo systemctl daemon-reload
```

</details>

## License

Copyright (c) 2026 Arrtoid. The code in this repository is free for
noncommercial use under the
[PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0),
see [LICENSE](LICENSE). You may use, change and share it, but not for commercial
purposes such as selling it or devices that include it.

It uses third-party software that keeps its own licenses, see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

The 3D model of the box is not part of this repository and is not covered by its
license. The terms on its Printables and MakerWorld pages apply.

Raspberry Pi is a trademark of Raspberry Pi Ltd. This project is not affiliated
with or endorsed by Raspberry Pi Ltd, Sonos, Behringer, Home Assistant or Music
Assistant. Their names are trademarks of their respective owners and are used
only to describe compatibility.
