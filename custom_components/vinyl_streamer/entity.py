# SPDX-FileCopyrightText: 2026 Arrtoid
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
"""Base for the entities."""

from homeassistant.helpers.device_registry import DeviceInfo
from homeassistant.helpers.entity import EntityDescription
from homeassistant.helpers.update_coordinator import CoordinatorEntity

from .const import DOMAIN
from .coordinator import VinylCoordinator


class VinylEntity(CoordinatorEntity[VinylCoordinator]):
    """One value from the status."""

    _attr_has_entity_name = True

    def __init__(self, coordinator: VinylCoordinator, description: EntityDescription) -> None:
        """Name the entity after its key in the status."""
        super().__init__(coordinator)
        entry_id = coordinator.config_entry.entry_id
        self.entity_description = description
        self._attr_translation_key = description.key
        self._attr_unique_id = f"{entry_id}_{description.key}"
        self._attr_device_info = DeviceInfo(
            identifiers={(DOMAIN, entry_id)}, name="Vinyl", model="Vinyl Streamer"
        )
