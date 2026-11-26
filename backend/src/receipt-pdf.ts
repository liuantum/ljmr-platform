/**
 * JMR Payment Receipt PDF Generator
 *
 * Generates an unofficial, JMR-branded payment acknowledgement / receipt
 * for renewals and service fee payments.
 */

import PDFDocument from 'pdfkit';

export interface ReceiptData {
  transactionId: string;
  amount: number | string;
  currency: string;
  status: string;
  paymentMethod: string;
  paymentType: 'online' | 'manual';
  createdAt: string;
  customerName: string;
  customerPhone?: string;
  customerEmail?: string;
  vehicleNumber?: string;
  documentKey?: string;
  utr?: string;
}

export async function generateReceiptPdf(data: ReceiptData): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    const doc = new PDFDocument({ margin: 40, size: 'A4' });
    const chunks: Buffer[] = [];

    doc.on('data', chunk => chunks.push(chunk));
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);

    // Top banner (Red theme)
    doc.rect(0, 0, doc.page.width, 60).fill('#B71C1C');
    doc.fillColor('#FFFFFF').fontSize(18).font('Helvetica-Bold').text('LALITHA JMR TRANSPORT SERVICES', 40, 18);
    doc.fontSize(10).font('Helvetica').text('Official Service Fee Receipt', 40, 40);

    doc.moveDown(3);
    const topY = 85;

    doc.fillColor('#212121').fontSize(14).font('Helvetica-Bold').text('PAYMENT RECEIPT', 40, topY);
    doc.fontSize(10).font('Helvetica').fillColor('#616161').text(`Receipt ID: ${data.transactionId}`, 40, topY + 18);
    doc.text(`Date & Time: ${new Date(data.createdAt).toLocaleString('en-IN')}`, 40, topY + 32);

    // Box with details
    const boxY = topY + 55;
    doc.rect(40, boxY, doc.page.width - 80, 140).fillAndStroke('#FAFAFA', '#E0E0E0');

    doc.fillColor('#333333').fontSize(10).font('Helvetica-Bold');
    doc.text('Bill To:', 55, boxY + 15);
    doc.font('Helvetica').text(data.customerName || 'Customer', 55, boxY + 30);
    if (data.customerPhone) doc.text(`Phone: ${data.customerPhone}`, 55, boxY + 45);
    if (data.customerEmail) doc.text(`Email: ${data.customerEmail}`, 55, boxY + 60);

    doc.font('Helvetica-Bold').text('Payment Information:', 300, boxY + 15);
    doc.font('Helvetica').text(`Method: ${data.paymentMethod || (data.paymentType === 'manual' ? 'UPI / Bank Transfer' : 'Online Gateway')}`, 300, boxY + 30);
    if (data.utr) doc.text(`UTR / Reference: ${data.utr}`, 300, boxY + 45);
    doc.text(`Status: ${data.status.toUpperCase()}`, 300, boxY + 60);

    // Itemized table
    const tableY = boxY + 160;
    doc.rect(40, tableY, doc.page.width - 80, 24).fill('#ECEFF1');
    doc.fillColor('#263238').fontSize(9).font('Helvetica-Bold');
    doc.text('Description', 50, tableY + 7);
    doc.text('Vehicle Number', 260, tableY + 7);
    doc.text('Amount (INR)', doc.page.width - 130, tableY + 7, { align: 'right', width: 80 });

    doc.font('Helvetica').fontSize(10).fillColor('#212121');
    const itemDesc = data.documentKey ? `Renewal Service Fee (${data.documentKey})` : 'Vehicle Document Facilitation Fee';
    doc.text(itemDesc, 50, tableY + 34);
    doc.text(data.vehicleNumber || '—', 260, tableY + 34);
    doc.text(`₹ ${Number(data.amount).toFixed(2)}`, doc.page.width - 130, tableY + 34, { align: 'right', width: 80 });

    doc.rect(40, tableY + 54, doc.page.width - 80, 1).fill('#CFD8DC');

    // Total
    doc.font('Helvetica-Bold').fontSize(11).fillColor('#B71C1C');
    doc.text('Total Paid:', doc.page.width - 240, tableY + 65);
    doc.text(`₹ ${Number(data.amount).toFixed(2)}`, doc.page.width - 130, tableY + 65, { align: 'right', width: 80 });

    // Important Notice
    const noticeY = tableY + 120;
    doc.rect(40, noticeY, doc.page.width - 80, 50).fill('#FFF8E1');
    doc.fillColor('#F57F17').fontSize(8).font('Helvetica-Bold').text('IMPORTANT NOTICE', 50, noticeY + 8);
    doc.font('Helvetica').fontSize(8).fillColor('#5D4037').text(
      'This receipt acknowledges the payment of JMR Transport Services facilitation fees only. Official government statutory taxes and challan fines are payable directly on Parivahan/e-Challan portals.',
      50,
      noticeY + 22,
      { width: doc.page.width - 100 }
    );

    // Footer
    doc.fillColor('#9E9E9E').fontSize(8).text(
      'Lalitha JMR Transport Services · Contact: +91 9949146688, 9177446688, 9989646688 · Unofficial Receipt',
      40,
      doc.page.height - 35,
      { align: 'center', width: doc.page.width - 80 }
    );

    doc.end();
  });
}

