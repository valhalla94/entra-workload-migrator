"""On-premises workload inventory collector.

Supports Windows (via WMI/WinRM) and Linux (via SSH) hosts to discover
services, users, and resource configurations for Terraform plan generation.
"""

import json
import logging
import platform
import subprocess
from dataclasses import dataclass, field, asdict
from pathlib import Path
from typing import Any

logger = logging.getLogger(__name__)


@dataclass
class ServiceAccount:
    name: str
    description: str
    host: str
    os_type: str
    enabled: bool = True
    groups: list[str] = field(default_factory=list)
    requires_m365_license: bool = False
    entra_role: str = "reader"


@dataclass
class WorkloadResource:
    hostname: str
    ip_address: str
    os_type: str
    os_version: str
    cpu_cores: int
    memory_gb: float
    disk_gb: float
    services: list[str] = field(default_factory=list)
    service_accounts: list[ServiceAccount] = field(default_factory=list)
    tags: dict[str, str] = field(default_factory=dict)


class InventoryCollector:
    """Collects on-premises workload inventory from local or remote hosts."""

    def __init__(self, output_dir: str = "./output"):
        self.output_dir = Path(output_dir)
        self.output_dir.mkdir(parents=True, exist_ok=True)
        self.resources: list[WorkloadResource] = []

    def collect_local(self) -> WorkloadResource:
        """Collect inventory from the local host."""
        logger.info("Collecting inventory from local host")
        os_type = "windows" if platform.system().lower() == "windows" else "linux"

        resource = WorkloadResource(
            hostname=platform.node(),
            ip_address=self._get_local_ip(),
            os_type=os_type,
            os_version=platform.version(),
            cpu_cores=self._get_cpu_count(),
            memory_gb=self._get_memory_gb(),
            disk_gb=self._get_disk_gb(),
            services=self._collect_services(os_type),
            service_accounts=self._collect_service_accounts(os_type),
            tags={"source": "local", "migrator_version": "0.1.0"},
        )
        self.resources.append(resource)
        logger.info("Local inventory collected: %s", resource.hostname)
        return resource

    def _get_local_ip(self) -> str:
        try:
            import socket
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
                s.connect(("8.8.8.8", 80))
                return s.getsockname()[0]
        except Exception:
            return "127.0.0.1"

    def _get_cpu_count(self) -> int:
        try:
            import os
            return os.cpu_count() or 1
        except Exception:
            return 1

    def _get_memory_gb(self) -> float:
        try:
            import psutil
            return round(psutil.virtual_memory().total / (1024 ** 3), 2)
        except ImportError:
            logger.warning("psutil not available, reporting 0 GB memory")
            return 0.0

    def _get_disk_gb(self) -> float:
        try:
            import psutil
            return round(psutil.disk_usage("/").total / (1024 ** 3), 2)
        except ImportError:
            return 0.0

    def _collect_services(self, os_type: str) -> list[str]:
        """Return list of running service names."""
        services: list[str] = []
        try:
            if os_type == "linux":
                result = subprocess.run(
                    ["systemctl", "list-units", "--type=service", "--state=running", "--no-pager", "--plain"],
                    capture_output=True, text=True, timeout=15
                )
                for line in result.stdout.splitlines():
                    parts = line.split()
                    if parts and parts[0].endswith(".service"):
                        services.append(parts[0].replace(".service", ""))
            elif os_type == "windows":
                result = subprocess.run(
                    ["powershell", "-Command",
                     "Get-Service | Where-Object {$_.Status -eq 'Running'} | Select-Object -ExpandProperty Name"],
                    capture_output=True, text=True, timeout=30
                )
                services = [s.strip() for s in result.stdout.splitlines() if s.strip()]
        except Exception as exc:
            logger.warning("Could not collect services: %s", exc)
        return services

    def _collect_service_accounts(self, os_type: str) -> list[ServiceAccount]:
        """Discover service accounts on the local host."""
        accounts: list[ServiceAccount] = []
        try:
            if os_type == "linux":
                with open("/etc/passwd") as passwd_file:
                    for line in passwd_file:
                        parts = line.strip().split(":")
                        if len(parts) >= 7 and int(parts[2]) < 1000 and int(parts[2]) > 0:
                            accounts.append(ServiceAccount(
                                name=parts[0],
                                description=parts[4] or parts[0],
                                host=platform.node(),
                                os_type=os_type,
                                enabled=True,
                                entra_role="contributor",
                            ))
        except Exception as exc:
            logger.warning("Could not collect service accounts: %s", exc)
        return accounts

    def save_inventory(self, filename: str = "inventory.json") -> Path:
        """Persist collected inventory to JSON for downstream Terraform plan generation."""
        output_path = self.output_dir / filename
        payload: dict[str, Any] = {
            "schema_version": "1.0",
            "resource_count": len(self.resources),
            "resources": [asdict(r) for r in self.resources],
        }
        output_path.write_text(json.dumps(payload, indent=2, default=str))
        logger.info("Inventory saved to %s", output_path)
        return output_path
