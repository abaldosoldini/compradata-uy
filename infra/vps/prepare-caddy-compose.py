#!/usr/bin/env python3
"""Insert the existing ingress network into the active n8n Compose manifest."""
import json
from pathlib import Path
import re
import subprocess
import sys


def block(lines, indent, key, start=0, end=None):
    end = len(lines) if end is None else end
    matcher = re.compile(r"^" + " " * indent + re.escape(key) + r":\s*(?:#.*)?$")
    found = [i for i in range(start, end) if matcher.fullmatch(lines[i])]
    if len(found) != 1:
        raise SystemExit(f"Se esperaba un bloque YAML {key} en la indentación {indent}")
    begin = found[0]
    for i in range(begin + 1, end):
        line = lines[i]
        if line.strip() and not line.lstrip().startswith("#") and len(line) - len(line.lstrip()) <= indent:
            return begin, i
    return begin, end


def children_indent(lines, begin, end):
    return min((len(line) - len(line.lstrip()) for line in lines[begin + 1:end]
                if line.strip() and not line.lstrip().startswith("#")), default=-1)


def edit(source):
    lines = source.splitlines()
    services, services_end = block(lines, 0, "services")
    caddy, caddy_end = block(lines, children_indent(lines, services, services_end),
                            "caddy", services + 1, services_end)
    networks, networks_end = block(lines, children_indent(lines, caddy, caddy_end),
                                  "networks", caddy + 1, caddy_end)
    nested_indent = children_indent(lines, networks, networks_end)
    top, top_end = block(lines, 0, "networks")
    top_indent = children_indent(lines, top, top_end)
    if min(nested_indent, top_indent) < 1:
        raise SystemExit("Las redes deben estar declaradas como bloques YAML")
    sequence = any(line.startswith(" " * nested_indent + "- ") for line in lines[networks + 1:networks_end])
    edits = [
        (networks + 1, [" " * nested_indent + ("- compradata_proxy" if sequence else "compradata_proxy: {}")]),
        (top + 1, [" " * top_indent + "compradata_proxy:",
                   " " * (top_indent + 2) + "external: true",
                   " " * (top_indent + 2) + "name: compradata-uy-staging_proxy"]),
    ]
    for index, addition in sorted(edits, reverse=True):
        lines[index:index] = addition
    return "\n".join(lines) + "\n"


def model(command):
    return json.loads(subprocess.check_output([*command, "config", "--format", "json"]))


def main():
    active, candidate, *command = sys.argv[1:]
    for path in (active, candidate):
        if not Path(path).is_absolute():
            raise SystemExit("Usar rutas absolutas para los manifiestos")
    original = model(command)
    networks = original["services"]["caddy"]["networks"]
    if set(networks) != {"frontend"} or original["networks"]["frontend"]["name"] != "n8n_frontend":
        raise SystemExit("La topología de Caddy difiere de la auditada")
    if "compradata_proxy" in original["networks"]:
        raise SystemExit("La clave de red compradata_proxy ya está en uso")
    Path(candidate).write_text(edit(Path(active).read_text(encoding="utf-8")), encoding="utf-8")
    indices = [i + 1 for i in range(len(command) - 1)
               if command[i] == "-f" and command[i + 1] == active]
    if len(indices) != 1:
        raise SystemExit("El manifiesto editable debe pertenecer al Compose activo")
    alternative = command.copy()
    alternative[indices[0]] = candidate
    prepared = model(alternative)
    attached = prepared["services"]["caddy"]["networks"].pop("compradata_proxy", False)
    network = prepared["networks"].pop("compradata_proxy", None)
    if isinstance(network, dict) and network.get("ipam") == {}:
        network.pop("ipam")
    if attached not in ({}, None) or network != {"external": True, "name": "compradata-uy-staging_proxy"} or original != prepared:
        raise SystemExit("Compose candidato modifica más que la red autorizada")
    print("Diferencia de Compose verificada: solo se agrega compradata_proxy a Caddy")


if __name__ == "__main__":
    main()
