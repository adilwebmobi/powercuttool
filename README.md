# PowerCutTool

**PowerCutTool** is a [SketchUp](https://www.sketchup.com) extension for furniture and casegoods production. It turns a SketchUp model into parts lists, cutting diagrams, labels and cost reports, and adds tools to check a job and fit handles before it goes to the workshop.

It is a modified version of [**OpenCutList**](https://github.com/lairdubois/lairdubois-opencutlist-sketchup-extension) by **L'Air du Bois**, and is not an official OpenCutList release. Inside SketchUp it still appears under the name **OpenCutList**.

> [!WARNING]
> This version is based on OpenCutList **8.0.0-lab**, which is still in development. Test it on a copy of your model before using it for production. The tools added by PowerCutTool have automated tests, but have not yet been validated inside SketchUp.

![Parts list](docs/img/capture-parts-list.jpg)

![Cutting diagrams](docs/img/capture-cutting-diagrams.jpg)

## Added by PowerCutTool

| Tool | What it does |
|---|---|
| **Production Check** | Lists problems before nesting: missing materials, non-standard thicknesses, parts larger than the sheet, missing edge banding, duplicate parts and more. Click a row to select the parts, or export the list to CSV for Excel. |
| **Place Handles** | Places or replaces handles on many doors and drawer fronts at once, with the position and edge gaps you choose. |
| **Remove Handles** | Removes them again. |

They are in the menu **Extensions > OpenCutList**, in English only. Read the [Production Tools guide](docs/03-production-tools.md) for the rules, options and limits.

## Included from OpenCutList

- **Parts list** by material, with edge banding, veneers and hardware
- **Cutting diagrams** for sheets and bars, including nesting of irregular shapes and grain direction
- **Labels**, **cost and weight reports** and **exploded views**
- **Smart tools** to draw, build, stretch, paint, orient and export parts
- **Exports**, including DXF

![Nesting](docs/img/capture-nesting.jpg)

![Labels](docs/img/capture-labels.jpg)

## Install

Requires **SketchUp 2017 or later**, on Windows or macOS.

1. Download [`ladb_opencutlist.rbz`](dist/ladb_opencutlist.rbz).
2. In SketchUp, open **Extension Manager** and click **Install Extension**.
3. Choose the downloaded file, then restart SketchUp.

Before you install:

- It **replaces** the official OpenCutList if you have it: the two cannot be installed side by side.
- Do not use OpenCutList's built-in updater. It installs the official version, without the PowerCutTool tools. If that happens, install the file above again.
- The Extension Warehouse only offers the official OpenCutList, not PowerCutTool.

## Units

Dimensions follow the units of your SketchUp model. Fractional inches and metric are both supported.

## Help

- PowerCutTool tools: [Production Tools guide](docs/03-production-tools.md)
- Everything else: [OpenCutList documentation](https://docs.opencutlist.org/) and [FAQ](https://docs.opencutlist.org/support/frequently-asked-questions)
- Building from source: [developer documentation](docs/00-index.md)

Please do not report problems with the PowerCutTool tools to the OpenCutList team.

## Credits

PowerCutTool exists thanks to **OpenCutList**, created by [L'Air du Bois](https://www.lairdubois.fr) and its [contributors](https://github.com/lairdubois/lairdubois-opencutlist-sketchup-extension/graphs/contributors). If it is useful to you, please [support the original project](https://opencollective.com/lairdubois-opencutlist-sketchup-extension/contribute).

## License

**GNU GPLv3**, like OpenCutList. [Read the license](LICENSE).

Changes from OpenCutList 8.0.0-lab (December 2026): added Production Check, Place Handles and Remove Handles in `src/ladb_opencutlist/ruby/production`, with their menu entries in `ruby/plugin.rb`, their tests and guide, and this README.
