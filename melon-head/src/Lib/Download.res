// Saves what `url` points at (a blob or data URL) as `filename`.
let url: (~filename: string, ~url: string) => unit = %raw(`function(filename, url) {
  var a = document.createElement('a');
  a.href = url;
  a.setAttribute('download', filename);
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
}`)

type blob
@new external makeBlob: (array<string>, {"type": string}) => blob = "Blob"
@val @scope("URL") external createObjectURL: blob => string = "createObjectURL"
@val @scope("URL") external revokeObjectURL: string => unit = "revokeObjectURL"

let triggerDownload = (filename, content, mimeType) => {
  let blobUrl = createObjectURL(makeBlob([content], {"type": mimeType}))
  url(~filename, ~url=blobUrl)
  // Mobile Safari aborts the download if the URL is revoked synchronously.
  setTimeout(() => revokeObjectURL(blobUrl), 1000)->ignore
}

let csv = (~filename, ~content) => triggerDownload(filename, content, "text/csv;charset=utf-8;")

/* Android WebView browsers (DuckDuckGo, ...) ignore the download attribute on
   blob links and appear to derive the extension from the MIME type alone,
   which failed for "text/vcard;charset=utf-8". "text/x-vcard" is the type
   Android maps to ".vcf". Blob strings are encoded as UTF-8 anyway. */
let vcard = (~filename, ~content) => triggerDownload(filename, content, "text/x-vcard")
