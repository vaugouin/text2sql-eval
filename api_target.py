"""Which fastapi-text2sql instance a script talks to (TEXT2SQL-EVAL-011).

The API runs as several instances side by side (blue 8186, green 8187, violet 8188, brown 8189
on the VPS), each a clone folder with its own `.env`; the version an instance serves says nothing
about its port. The evaluator used to derive the port from the parity of the version (even patch
on API_PORT_BLUE, odd on API_PORT_GREEN), which left violet and brown out of reach and would
measure the wrong instance the day a version moves to its tandem. A target is now named:

- `--api-url http://host:port` (or LOAD_API_BASE for the load bench), taken as is;
- `--instance <name>`, resolved through TEXT2SQL_API_INSTANCES (`name:port,...`) on the host of
  TEXT2SQL_API_URL;
- neither: the old parity rule, kept as a deprecated fallback that prints a warning.

Before a run, `GET /` of the target tells its `api_version` and `instance`; `check_identity`
turns a mismatch with what the run expects into a list of errors, so the caller stops before the
first question instead of storing hundreds of answers under the wrong version.

Standard library only: the load bench and the small test scripts import it without pandas.
"""
import json
import os
import urllib.error
import urllib.request
from urllib.parse import urlparse

# The four instances of 2026-11-19 (fastapi-text2sql doc/instances.md). The .env may override the
# list, for a test instance on another port or a fifth colour.
DEFAULT_INSTANCES = "blue:8186,green:8187,violet:8188,brown:8189"


def _env(env, name, default=""):
    source = os.environ if env is None else env
    value = source.get(name)
    return default if value is None or str(value).strip() == "" else str(value).strip()


def read_env_file(path):
    """KEY=value lines of a .env file as a dict (no interpolation); {} when the file is absent."""
    values = {}
    try:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    key, value = line.split("=", 1)
                    values[key.strip()] = value.strip().strip('"').strip("'")
    except OSError:
        pass
    return values


def instances(env=None):
    """{name: port} from TEXT2SQL_API_INSTANCES, or the four known instances."""
    result = {}
    for item in _env(env, "TEXT2SQL_API_INSTANCES", DEFAULT_INSTANCES).split(","):
        name, sep, port = item.strip().partition(":")
        if sep and name.strip() and port.strip().isdigit():
            result[name.strip().lower()] = int(port.strip())
    return result


def _host_base(env=None):
    parsed = urlparse(_env(env, "TEXT2SQL_API_URL", "http://localhost"))
    return f"{parsed.scheme or 'http'}://{parsed.hostname or 'localhost'}"


def resolve(api_url="", instance="", api_version="", env=None):
    """The target as a dict: base_url, instance (expected name or None), source, warning.

    source is 'url', 'instance' or 'parity'. Raises ValueError for an unknown instance name or a
    version the parity fallback cannot read."""
    api_url = (api_url or "").strip().rstrip("/")
    instance = (instance or "").strip().lower()
    if api_url:
        parsed = urlparse(api_url)
        if not (parsed.scheme and parsed.hostname and parsed.port):
            raise ValueError(f"--api-url needs a scheme and a port, e.g. http://localhost:8188 (got {api_url!r})")
        return {"base_url": api_url, "instance": instance or None, "source": "url", "warning": None}
    if instance:
        known = instances(env)
        if instance not in known:
            raise ValueError(f"unknown instance {instance!r}; known: {', '.join(sorted(known))} "
                             "(TEXT2SQL_API_INSTANCES in .env)")
        return {"base_url": f"{_host_base(env)}:{known[instance]}", "instance": instance,
                "source": "instance", "warning": None}
    try:
        patch = int(str(api_version).split(".")[2])
    except (IndexError, ValueError):
        raise ValueError(f"no --instance or --api-url, and {api_version!r} is not a version the "
                         "parity fallback can read")
    even = patch % 2 == 0
    port = int(_env(env, "API_PORT_BLUE", "8000") if even else _env(env, "API_PORT_GREEN", "8001"))
    return {"base_url": f"{_host_base(env)}:{port}", "instance": None, "source": "parity",
            "warning": (f"no --instance or --api-url: port {port} derived from the parity of "
                        f"{api_version} ({'even, API_PORT_BLUE' if even else 'odd, API_PORT_GREEN'}). "
                        "Deprecated since TEXT2SQL-EVAL-011: violet and brown are out of reach "
                        "this way. Name the instance.")}


def fetch_identity(base_url, api_key="", timeout=15):
    """GET / of the target: {status, api_version, instance, bktrees_ready}, never raises."""
    request = urllib.request.Request(base_url.rstrip("/") + "/")
    if api_key:
        request.add_header("X-API-Key", api_key)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            body = json.loads(response.read().decode("utf-8") or "{}")
            status = response.status
    except urllib.error.HTTPError as e:
        return {"status": e.code, "api_version": None, "instance": None, "bktrees_ready": None}
    except Exception as e:  # noqa: BLE001 - reported to the caller as unreachable
        return {"status": f"unreachable ({type(e).__name__}: {e})", "api_version": None,
                "instance": None, "bktrees_ready": None}
    body = body if isinstance(body, dict) else {}
    return {"status": status, "api_version": body.get("api_version"), "instance": body.get("instance"),
            "bktrees_ready": body.get("bktrees_ready")}


def check_identity(target, identity, api_version=""):
    """Errors that must stop a run before its first question; empty when the target is right."""
    errors = []
    if identity.get("status") != 200:
        errors.append(f"{target['base_url']}/ answers {identity.get('status')}, not 200")
        return errors
    if api_version and identity.get("api_version") != api_version:
        errors.append(f"{target['base_url']} serves api_version {identity.get('api_version')}, "
                      f"not {api_version}")
    expected = target.get("instance")
    seen = identity.get("instance")
    if expected and seen and seen.lower() != expected:
        errors.append(f"{target['base_url']} is instance {seen}, not {expected}")
    return errors
