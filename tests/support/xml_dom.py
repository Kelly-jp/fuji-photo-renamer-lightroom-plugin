"""Test-only LrXml/LrMD5 adapter. Encode untrusted text as data, never Lua source."""
import hashlib
from pathlib import Path
import sys
from xml.etree import ElementTree


def name(tag):
    namespace, _, local = tag.rpartition("}")
    return namespace.lstrip("{").encode().hex(), local.encode().hex()


def emit(node):
    print("E", *name(node.tag), (node.text or "").encode().hex())
    for key, value in node.attrib.items():
        print("A", *name(key), value.encode().hex())
    for child in node:
        emit(child)
    print("/")


if __name__ == "__main__":
    data = Path(sys.argv[2]).read_bytes()
    if sys.argv[1] == "digest":
        print(hashlib.md5(data, usedforsecurity=False).hexdigest())
    else:
        try:
            emit(ElementTree.fromstring(data))
        except (ElementTree.ParseError, ValueError):
            print("invalid")
