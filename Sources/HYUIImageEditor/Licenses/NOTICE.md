# HYUIImageEditor source notices

TelegramEditorGeometry.swift adapts the crop handle geometry, aspect presets,
orientation, adjustment keys and slider ranges from Telegram-iOS contributors.
Upstream revision 4334a025cfdfcbf10ed5d98d5f07914797e7c19f

- submodules/TelegramUI/Components/MediaCropComponent/Sources/MediaCropGeometry.swift
- submodules/TelegramUI/Components/MediaEditor/Sources/MediaEditorValues.swift

The crop controls and brush presentation also draw on these upstream files.

- submodules/TelegramUI/Components/MediaEditor/Sources/MediaEditorCropPerspective.swift
- submodules/TelegramUI/Components/MediaCropComponent/Sources/MediaCropPhotosStyleGeometry.swift
- submodules/DrawingUI/Sources/ToolsComponent.swift

Resources/Editor.xcassets contains toolbar icons and brush artwork from the same revision.
The original image sets, names and metadata are retained.

- submodules/TelegramUI/Images.xcassets/Media Editor
- submodules/TelegramUI/Images.xcassets/Navigation
- submodules/LegacyComponents/LegacyImages.xcassets/Editor

https://github.com/TelegramMessenger/Telegram-iOS/tree/4334a025cfdfcbf10ed5d98d5f07914797e7c19f/submodules/TelegramUI/Components

These excerpts retain the original GNU GPL version 2 or later terms.
See https://telegram.org/apps and GPL-2.0.txt. The internal-use notice does not
replace the upstream license. Review licensing before external distribution.
