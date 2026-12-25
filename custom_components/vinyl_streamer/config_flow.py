# SPDX-FileCopyrightText: 2026 Arrtoid
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
"""Adds a Vinyl Streamer: found by itself, by a search, or by its IP address."""

import asyncio
from typing import Any

import voluptuous as vol
from yarl import URL
from zeroconf import IPVersion, ServiceStateChange
from zeroconf.asyncio import AsyncServiceBrowser, AsyncServiceInfo

from homeassistant.components.zeroconf import async_get_async_instance
from homeassistant.config_entries import ConfigFlow, ConfigFlowResult
from homeassistant.const import CONF_HOST
from homeassistant.core import HomeAssistant
from homeassistant.helpers.selector import SelectOptionDict, SelectSelector, SelectSelectorConfig
from homeassistant.helpers.service_info.zeroconf import ZeroconfServiceInfo
from homeassistant.helpers.update_coordinator import UpdateFailed

from .const import DOMAIN, SERVICE_TYPE
from .coordinator import async_get_status

TITLE = "Vinyl Streamer"
SEARCH_TIME = 4  # seconds


async def _async_search(hass: HomeAssistant) -> dict[str, AsyncServiceInfo]:
    """Return every Vinyl Streamer that answers, by IPv4 address."""
    zeroconf = (await async_get_async_instance(hass)).zeroconf
    names: set[str] = set()

    def on_change(name: str, state_change: ServiceStateChange, **_: Any) -> None:
        if state_change is ServiceStateChange.Removed:
            names.discard(name)
        else:
            names.add(name)

    browser = AsyncServiceBrowser(zeroconf, SERVICE_TYPE, handlers=[on_change])
    await asyncio.sleep(SEARCH_TIME)
    await browser.async_cancel()

    found = {}
    for name in names:
        info = AsyncServiceInfo(SERVICE_TYPE, name)
        if await info.async_request(zeroconf, 3000):
            for address in info.parsed_addresses(IPVersion.V4Only)[:1]:
                found[address] = info
    return found


class VinylConfigFlow(ConfigFlow, domain=DOMAIN):
    """The steps for adding a Vinyl Streamer."""

    _host: str
    _found: dict[str, AsyncServiceInfo]

    async def async_step_user(self, user_input: dict[str, Any] | None = None) -> ConfigFlowResult:
        """Choose between searching and entering the address."""
        return self.async_show_menu(step_id="user", menu_options=["search", "manual"])

    async def async_step_search(self, user_input: dict[str, Any] | None = None) -> ConfigFlowResult:
        """Search the network and let the user pick one."""
        errors = {}
        if user_input is None:
            configured = {entry.data[CONF_HOST] for entry in self._async_current_entries()}
            found = await _async_search(self.hass)
            self._found = {host: info for host, info in found.items() if host not in configured}
            if not self._found:
                if found:
                    return self.async_abort(reason="already_configured")
                return await self._async_show_manual({"base": "not_found"})
        else:
            host = user_input[CONF_HOST]
            info = self._found[host]
            await self._async_identify(
                host, info.server or "", info.decoded_properties.get("id")
            )
            if await self._async_answers(host):
                return self.async_create_entry(title=TITLE, data={CONF_HOST: host})
            errors["base"] = "cannot_connect"

        options = [
            SelectOptionDict(value=host, label=f"{(info.server or '').rstrip('.')} ({host})")
            for host, info in self._found.items()
        ]
        return self.async_show_form(
            step_id="search",
            data_schema=vol.Schema(
                {
                    vol.Required(CONF_HOST, default=options[0]["value"]): SelectSelector(
                        SelectSelectorConfig(options=options)
                    )
                }
            ),
            errors=errors,
        )

    async def async_step_manual(self, user_input: dict[str, Any] | None = None) -> ConfigFlowResult:
        """Enter the address."""
        if user_input is None:
            return await self._async_show_manual({})
        # Also accept the whole address of the stream.
        text = user_input[CONF_HOST].strip()
        try:
            host = URL(text if "://" in text else f"http://{text}").host
        except ValueError:
            host = None
        if not host:
            return await self._async_show_manual({CONF_HOST: "invalid_host"}, text)
        self._async_abort_entries_match({CONF_HOST: host})
        if not await self._async_answers(host):
            return await self._async_show_manual({"base": "cannot_connect"}, text)
        return self.async_create_entry(title=TITLE, data={CONF_HOST: host})

    async def _async_show_manual(self, errors: dict[str, str], host: str = "") -> ConfigFlowResult:
        return self.async_show_form(
            step_id="manual",
            data_schema=vol.Schema(
                {vol.Required(CONF_HOST, description={"suggested_value": host}): str}
            ),
            errors=errors,
        )

    async def async_step_zeroconf(self, discovery_info: ZeroconfServiceInfo) -> ConfigFlowResult:
        """Home Assistant found one by itself."""
        # The stream is only available over IPv4.
        host = next((str(ip) for ip in discovery_info.ip_addresses if ip.version == 4), None)
        if host is None:
            return self.async_abort(reason="cannot_connect")
        await self._async_identify(
            host, discovery_info.hostname, discovery_info.properties.get("id")
        )
        if not await self._async_answers(host):
            return self.async_abort(reason="cannot_connect")
        self._host = host
        self.context["title_placeholders"] = {"name": f"{TITLE} ({host})"}
        return await self.async_step_confirm()

    async def async_step_confirm(self, user_input: dict[str, Any] | None = None) -> ConfigFlowResult:
        """Ask before adding one that Home Assistant found by itself."""
        if user_input is not None:
            return self.async_create_entry(title=TITLE, data={CONF_HOST: self._host})
        self._set_confirm_only()
        return self.async_show_form(
            step_id="confirm", description_placeholders={"host": self._host}
        )

    async def _async_identify(self, host: str, hostname: str, device_id: str | None) -> None:
        """Stop if this one is already added, and update its address if it has changed."""
        for entry in self._async_current_entries():
            # One that was added by address has no id until it is found on the network.
            if entry.unique_id is None and entry.data[CONF_HOST] in (host, hostname.rstrip(".")):
                self.hass.config_entries.async_update_entry(entry, unique_id=device_id)
        await self.async_set_unique_id(device_id or host, raise_on_progress=False)
        self._abort_if_unique_id_configured(updates={CONF_HOST: host})
        self._async_abort_entries_match({CONF_HOST: host})

    async def _async_answers(self, host: str) -> bool:
        try:
            await async_get_status(self.hass, host)
        except UpdateFailed:
            return False
        return True
