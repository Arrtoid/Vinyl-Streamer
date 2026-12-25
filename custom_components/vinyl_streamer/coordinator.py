# SPDX-FileCopyrightText: 2026 Arrtoid
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
"""Reads the status of the Vinyl Streamer."""

from datetime import timedelta
import logging
from typing import Any

from aiohttp import ClientError, ClientTimeout

from homeassistant.config_entries import ConfigEntry
from homeassistant.const import CONF_HOST
from homeassistant.core import HomeAssistant
from homeassistant.helpers.aiohttp_client import async_get_clientsession
from homeassistant.helpers.update_coordinator import DataUpdateCoordinator, UpdateFailed

from .const import DOMAIN, PORT

type VinylConfigEntry = ConfigEntry[VinylCoordinator]


async def async_get_status(hass: HomeAssistant, host: str) -> dict[str, Any]:
    """Return the status, or raise UpdateFailed if there is no Vinyl Streamer."""
    try:
        async with async_get_clientsession(hass).get(
            f"http://{host}:{PORT}/status", timeout=ClientTimeout(total=5)
        ) as response:
            response.raise_for_status()
            status = await response.json()
    except (ClientError, TimeoutError, ValueError) as err:
        raise UpdateFailed(f"No answer from {host}: {err}") from err
    if not isinstance(status, dict) or not {"playing", "sound_card", "listeners"} <= status.keys():
        raise UpdateFailed(f"{host} is not a Vinyl Streamer")
    return status


class VinylCoordinator(DataUpdateCoordinator[dict[str, Any]]):
    """Polls the status."""

    def __init__(self, hass: HomeAssistant, entry: VinylConfigEntry) -> None:
        """Set the address and the interval."""
        super().__init__(
            hass,
            logging.getLogger(__package__),
            config_entry=entry,
            name=DOMAIN,
            update_interval=timedelta(seconds=5),
        )
        self.host: str = entry.data[CONF_HOST]
        self.stream_url = f"http://{self.host}:{PORT}/stream"

    async def _async_update_data(self) -> dict[str, Any]:
        return await async_get_status(self.hass, self.host)
