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
  section:last-of-type { font-size: 28pt }
</style>
<section>Marigold</section>
<section>Evergreen</section>
<!-- Keep the independent marker beside the match. The PDF viewer may
     scroll the matched line to the lower edge of a zoomed viewport. -->
<section>Orchard Lighthouse</section>`;

// PDFKit inspects the saved bytes. Vision independently checks what the
// Chromium PDF viewer paints. Only dimensions of known fixture words leave it.
const inspector = `
import Foundation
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
      const response = await call('Page.printToPDF',{pageRanges,preferCSSPageSize:true,displayHeaderFooter:false});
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
    const width = async (word,minimum=0.085,absent=[])=>{
      for (let i=0;i<6;i++) {
        await delay(550);
        const {data} = await call('Page.captureScreenshot',{format:'png'});
        const image = dir+'/viewer.png';
        writeFileSync(image,Buffer.from(data,'base64'));
        const sizes = JSON.parse(inspect(image));
        console.log('pdf_viewer_words',JSON.stringify(sizes));
        if (sizes[word]>minimum && absent.every(name=>!sizes[name])) return sizes[word];
      }
      throw Error('PDF viewer did not show '+word+' at the expected scale');
    };
    const initial = await width('Marigold');
    const menu = title=>assert(ax('menu_click_path','Navigate|'+title).clicked);
    try {
      menu('Zoom In');
      const enlarged = await width('Marigold',initial*1.04);
      console.log('pdf_viewer_zoom_passed',enlarged/initial);
    } finally { menu('Actual Size'); }
    await width('Marigold',0.12,['Orchard','Lighthouse']);
    ax('native-keycode','3','command');
    await delay(650);
    ax('native-key','Orchard');
    await delay(350);
    assert.equal(ax('focused_text').count,1,'Find must own keyboard focus');
    assert(ax('dump').some(row=>row.AXValue==='Orchard'),'Find did not receive the query');
    console.log('pdf_find_field_passed');
    ax('native-keycode','36');
    // Chromium captures only the page surface. Require the last page's
    // distinct marker at reading scale as well as the real match.
    await width('Orchard',0.12,['Marigold']);
    await width('Lighthouse',0.12,['Marigold']);
    ax('native-keycode','53');
    console.log('pdf_viewer_find_last_page_passed');
  } finally {
    server.close();
    server.closeAllConnections();
    rmSync(dir,{recursive:true,force:true});
  }
}
