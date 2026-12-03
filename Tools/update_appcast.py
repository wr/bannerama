#!/usr/bin/env python3
"""Adds a release to appcast.xml, the list of releases that Sparkle (the app's updater) reads."""

import argparse
import os
import xml.etree.ElementTree as ET
from datetime import datetime, timezone

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)


def empty_appcast() -> ET.ElementTree:
    # No explicit xmlns:sparkle here: register_namespace adds it, and a second
    # copy makes Sparkle refuse the whole feed.
    rss = ET.Element("rss", attrib={"version": "2.0"})
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "Bannerama"
    ET.SubElement(channel, "link").text = "https://github.com/wr/bannerama"
    ET.SubElement(channel, "description").text = "Bannerama updates"
    ET.SubElement(channel, "language").text = "en"
    return ET.ElementTree(rss)


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--appcast", required=True)
    p.add_argument("--version", required=True, help="the version people see (CFBundleShortVersionString)")
    p.add_argument("--build", required=True, help="the build number (CFBundleVersion): the one Sparkle compares")
    p.add_argument("--min-system", required=True, help="the oldest macOS the app runs on")
    p.add_argument("--url", required=True)
    p.add_argument("--length", required=True)
    p.add_argument("--signature", required=True)
    p.add_argument("--notes-html", required=True, help="file holding the release notes as HTML")
    args = p.parse_args()

    tree = ET.parse(args.appcast) if os.path.exists(args.appcast) else empty_appcast()
    channel = tree.getroot().find("channel")
    if channel is None:
        return 1

    # Running it twice for one version replaces the entry.
    for old in channel.findall("item"):
        v = old.find("{%s}shortVersionString" % SPARKLE)
        if v is not None and v.text == args.version:
            channel.remove(old)

    item = ET.Element("item")
    ET.SubElement(item, "title").text = f"Bannerama {args.version}"
    ET.SubElement(item, "pubDate").text = datetime.now(timezone.utc).strftime("%a, %d %b %Y %H:%M:%S +0000")
    ET.SubElement(item, "{%s}shortVersionString" % SPARKLE).text = args.version
    ET.SubElement(item, "{%s}version" % SPARKLE).text = args.build
    ET.SubElement(item, "{%s}minimumSystemVersion" % SPARKLE).text = args.min_system
    # The notes ride inside the feed, so no web page has to be hosted for them.
    with open(args.notes_html, encoding="utf-8") as f:
        ET.SubElement(item, "description").text = f.read()
    ET.SubElement(item, "enclosure", attrib={
        "url": args.url,
        "type": "application/octet-stream",
        "length": str(args.length),
        "{%s}edSignature" % SPARKLE: args.signature,
    })

    items = channel.findall("item")
    channel.insert(list(channel).index(items[0]) if items else len(list(channel)), item)

    ET.indent(tree, space="  ")
    tree.write(args.appcast, encoding="utf-8", xml_declaration=True)
    print(f"updated {args.appcast} with {args.version} (build {args.build})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
