# Vinyl Streamer

Turns a Raspberry Pi Zero W and a USB sound card into a network stream for a
turntable:

    turntable -> Behringer UCA202 -> Pi -> http://<pi-ip>:8000/stream -> Music Assistant -> Sonos

`vinylstream` is one small C program. It captures from the first sound card with
an input, encodes MP3 (320 kbit/s, 48 kHz by default) and serves it over HTTP.
While the sound card is missing it sends silence, so players stay connected, and
it reopens the card when it returns. systemd starts it at boot and restarts it
if it stops.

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

    ssh <user>@vinyl.local

Then download and run the installer on the Pi. It is a single file, so there is
nothing to unpack:

    wget -O install.sh https://raw.githubusercontent.com/Arrtoid/Vinyl-Streamer/main/install.sh
    sudo bash install.sh

The script compiles the program on the Pi and starts the service, which takes a
few minutes. It ends by showing the address of the stream and whether everything
works, and you see the same text every time you log in. It stops with a message
if another program already uses port 8000 or the sound card.

If `vinyl.local` is not found, use the IP address of the Pi, which your router
shows. Reserve that address for the Pi in the router, so that the address of the
stream does not change.

### 3. Play the stream

In Music Assistant, open Radio, add a station by URL and enter the address that
the script printed:

    http://<pi-ip>:8000/stream

The stream has no password. Keep it on your home network and do not open port
8000 to the internet.

### 4. Add the station icon (optional)

<img src="vinyl-icon.png" alt="Vinyl record with a tonearm on a purple background" width="120">

You are welcome to use this icon for your own station, under the same
noncommercial [license](LICENSE) as the rest of the repository.

1. In Music Assistant, open the station under Radio.
2. Open the menu with three dots at the top right and choose **Edit radio
   station**.
3. Paste this address in the image field and save:

       https://raw.githubusercontent.com/Arrtoid/Vinyl-Streamer/main/vinyl-icon.png

## 3D-printed box

There is a 3D-printed box that fits the UCA202 and the Pi Zero W. The files and
the parts list are on:

- [Printables](https://www.printables.com/model/1862032-vinyl-streamer-box-for-music-assistant-sonos)
- [MakerWorld](https://makerworld.com/models/3380485)

## Settings

    sudo vinyl-setup

opens a menu for bitrate, sound card and record detection level. The settings
are stored in `/etc/vinylstream.conf`.

## Home Assistant

Home Assistant can see whether a record is playing, and start and stop the
speakers for you.

### Sensors

`http://<pi-ip>:8000/status` returns:

    {"playing":true,"sound_card":true,"listeners":1,"level_db":-21.4}

`playing` turns true after about 3 seconds of music and false after about 30
seconds without. Clicks and the run-out groove do not count as music. It works
even when nobody is listening to the stream.

Add this to `configuration.yaml`, replace `<pi-ip>` and restart Home Assistant.
If the file already has a `rest:` section, add the entry to that list instead.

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

To show the values on a dashboard, add a card, choose **Manual** and paste:

```yaml
type: entities
title: Turntable
entities:
  - binary_sensor.vinyl_playing
  - binary_sensor.vinyl_sound_card
  - sensor.vinyl_listeners
```

### Start and stop the speakers automatically

This needs the Music Assistant integration in Home Assistant. The speakers start
a few seconds after the music and stop after about 5 minutes of silence, which
leaves time to turn the record over.

1. To play on several speakers, open **Settings > Players > Add group player** in
   Music Assistant, name the group `Vinyl` and tick the speakers. With one
   speaker, use that player instead.
2. Find the player's entity in Home Assistant under the Music Assistant
   integration. The example uses `media_player.vinyl`.
3. Create an automation, choose **Edit in YAML**, paste this and replace
   `<pi-ip>` and, if needed, the player:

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

A record takes over if the speakers are playing something else. If noise starts
the speakers, or quiet music does not, adjust the record detection level with
`sudo vinyl-setup`.

## Troubleshooting

    systemctl status vinylstream
    journalctl -u vinylstream -n 20

- **Sound card not found:** check the USB cable. The program finds the card by
  itself when it is back.
- **Choppy sound:** choose a lower bitrate with `sudo vinyl-setup`.

## Update or uninstall

To update, run the two installation commands again. Your settings are kept.

To uninstall:

    sudo systemctl disable --now vinylstream
    sudo rm -f /etc/systemd/system/vinylstream.service /etc/vinylstream.conf \
        /etc/update-motd.d/50-vinylstream /usr/local/bin/vinylstream \
        /usr/local/bin/vinyl-setup
    sudo systemctl daemon-reload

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
