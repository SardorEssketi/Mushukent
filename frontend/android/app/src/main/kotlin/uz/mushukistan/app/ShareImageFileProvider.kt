package uz.mushukistan.app

import androidx.core.content.FileProvider

/** Serves the Instagram Story card from the cache's share/ folder (res/xml/share_file_paths.xml).
 * Its own class so it never clashes with the FileProviders that plugins declare. */
class ShareImageFileProvider : FileProvider()
