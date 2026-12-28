// Only synthetic documents in an isolated macOS site-controls profile.
// No printer, document picker, clipboard or permanent files are involved.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {once} from 'node:events';
import {mkdtempSync,rmSync,writeFileSync} from 'node:fs';
import {createServer} from 'node:http';
import {setTimeout as delay} from 'node:timers/promises';

const fixture = `<!DOCTYPE html>
<meta charset="utf-8">
<title>Local print test</title>
<style>
  @page { size: letter; margin: 0 }
  body { margin: 0; font: bold 40pt Helvetica, sans-serif; text-align: center; color: black }
  section { padding-top: 1.6in }
  section + section { break-before: page }
  .marker { display: inline-block; width: .42in; height: .42in; margin-right: .3in;
    background: #e300bb; print-color-adjust: exact; -webkit-print-color-adjust: exact }
</style>
<section>Marigold</section>
<section>Evergreen</section>
<!-- A page-specific swatch remains visible beside the highlighted match
     even when Chromium scrolls the line to the bottom of the viewport. -->
<section><span class="marker"></span>Orchard<p>Lighthouse</p></section>`;

// PDFKit inspects the saved bytes. Vision independently checks what the
// Chromium PDF viewer paints. Only fixture measurements leave it.
const inspector = `
import AppKit
import PDFKit
import Vision
let arguments = CommandLine.arguments
let url = URL(fileURLWithPath: arguments[1])
let markers = ["Marigold", "Evergreen", "Orchard", "Lighthouse"]
if url.pathExtension == "pdf" {
    let expected = Array(arguments.dropFirst(2))
    guard let pdf = PDFDocument(url: url), pdf.pageCount == expected.count else {
        fatalError("Unexpected PDF page count")
    }
    for (index, title) in expected.enumerated() {
        guard let text = pdf.page(at: index)?.string,
              markers.dropLast().filter({ text.contains($0) }) == [title],
              text.contains("Lighthouse") == (title == "Orchard") else {
            fatalError("Unexpected PDF page content or order")
        }
    }
} else {
    let request = VNRecognizeTextRequest()
    request.customWords = markers
    request.recognitionLevel = .accurate
    try VNImageRequestHandler(url: url).perform([request])
    var widths: [String: Double] = [:]
    // The PDF thumbnail rail is on the left. A multiword thumbnail can
    // be wider than a single word in the actual page, even before Find.
    for observation in request.results ?? [] {
        guard observation.boundingBox.midX > 0.26 else { continue }
        guard let text = observation.topCandidates(1).first?.string else { continue }
        for word in markers where text.localizedCaseInsensitiveContains(word) {
            widths[word] = max(widths[word] ?? 0, Double(observation.boundingBox.width))
        }
    }
    // Check a second, non-text marker independent of OCR and the query.
    // Sampling the document body also excludes the thumbnail swatch.
    let bitmap = NSBitmapImageRep(data: try Data(contentsOf: url))!
    var hits = 0
    for y in stride(from: 0, to: bitmap.pixelsHigh, by: 4) {
        for x in stride(from: bitmap.pixelsWide * 3 / 10, to: bitmap.pixelsWide, by: 4) {
            if let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
               c.redComponent > 0.7, c.greenComponent < 0.25, c.blueComponent > 0.5 {
                hits += 1
            }
        }
    }
    widths["swatchSamples"] = Double(hits)
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: widths))
}
`;

export async function pdfCheck({evaluate,call,navigate,ax}) {
  assert.equal(process.env.RUNNER_ENVIRONMENT,'github-hosted');
  const dir = mkdtempSync(process.env.RUNNER_TEMP+'/kestrel-pdf-');
  let paper;
  const server = createServer((req,res)=>{
    res.setHeader('Cache-Control','no-store');
    if (req.url==='/paper.pdf' && paper) {
      res.writeHead(200,{'Content-Type':'application/pdf','Content-Length':paper.length});
      res.end(paper);
    } else if (req.url==='/article') {
      res.writeHead(200,{'Content-Type':'text/html; charset=utf-8'});
      res.end(fixture);
    } else {
      res.writeHead(404);
      res.end();
    }
  });
  try {
    server.listen(0,'127.0.0.1');
    await once(server,'listening');
    const origin = 'http://127.0.0.1:'+server.address().port;
    writeFileSync(dir+'/inspect.swift',inspector);
    execFileSync('swiftc',[dir+'/inspect.swift','-o',dir+'/inspect'],{timeout:90000});
    const inspect = (...args)=>execFileSync(dir+'/inspect',args,{encoding:'utf8',timeout:20000});
    await navigate(origin+'/article');
    assert(await evaluate('document.querySelectorAll("section").length===3'));
    async function print(pageRanges,...expected) {
      const response = await call('Page.printToPDF',{pageRanges,printBackground:true,preferCSSPageSize:true,displayHeaderFooter:false});
      const data = Buffer.from(response.data,'base64');
      assert.equal(data.subarray(0,5).toString(),'%PDF-');
      const file = dir+'/'+(pageRanges||'all')+'.pdf';
      writeFileSync(file,data);
      inspect(file,...expected);
      return data;
    }
    paper = await print('','Marigold','Evergreen','Orchard');
    await print('2-3','Evergreen','Orchard');
    console.log('print_full_and_range_pdfkit_passed');

    await navigate(origin+'/paper.pdf');
    await delay(1500);
    // Decline only the recognised macOS local network discovery prompt.
    for (let i=0;i<3;i++) {
      if (!ax('dismiss-local-network',dir+'/discovery.png').dismissed) break;
      await delay(750);
    }
    const verifyPage = async (word,minimum=0.085)=>{
      for (let i=0;i<6;i++) {
        await delay(550);
        const {data} = await call('Page.captureScreenshot',{format:'png'});
        const image = dir+'/viewer.png';
        writeFileSync(image,Buffer.from(data,'base64'));
        const sizes = JSON.parse(inspect(image));
        console.log('pdf_viewer_words',JSON.stringify(sizes));
        const finalPage = word==='Orchard';
        if (finalPage) {
          // Highlighting the query makes OCR of the selected word unreliable.
          // The swatch beside it is unique to the PDFKit-verified last page.
          // The body must change from zero samples to a full-size swatch.
          if (!sizes.Marigold && sizes.swatchSamples>=64) return sizes.swatchSamples;
        } else if (sizes[word]>minimum && !sizes.Orchard && sizes.swatchSamples===0) {
          return sizes[word];
        }
      }
      throw Error('PDF viewer did not show '+word+' at the expected scale');
    };
    const initial = await verifyPage('Marigold');
    const menu = title=>assert(ax('menu_click_path','Navigate|'+title).clicked);
    try {
      menu('Zoom In');
      const enlarged = await verifyPage('Marigold',initial*1.04);
      console.log('pdf_viewer_zoom_passed',enlarged/initial);
    } finally { menu('Actual Size'); }
    await verifyPage('Marigold',0.12);
    ax('native-keycode','3','command');
    await delay(650);
    ax('native-key','Orchard');
    await delay(350);
    assert.equal(ax('focused_text').count,1,'Find must own keyboard focus');
    assert(ax('dump').some(row=>row.AXValue==='Orchard'),'Find did not receive the query');
    console.log('pdf_find_field_passed');
    ax('native-keycode','36');
    // Page.captureScreenshot excludes Kestrel's Find field.
    await verifyPage('Orchard');
    ax('native-keycode','53');
    await delay(500);
    assert.equal(ax('count','Close Find').count,0,'Escape did not close Find');
    console.log('pdf_viewer_find_last_page_passed');
  } finally {
    server.close();
    server.closeAllConnections();
    rmSync(dir,{recursive:true,force:true});
  }
}
