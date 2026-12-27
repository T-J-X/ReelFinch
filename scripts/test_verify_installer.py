"""Offline receipt-version checks; no native tools, app, or package needed."""

import unittest
import xml.etree.ElementTree as ET

from verify_installer import verify_receipt_version


class ReceiptVersionTests(unittest.TestCase):
    source = {'CFBundleShortVersionString': '0.1.14', 'CFBundleVersion': '15'}

    def test_matching_receipt_version(self):
        verify_receipt_version(ET.fromstring('<pkg-info version="0.1.14.15"/>'), self.source)

    def test_wrong_receipt_version(self):
        for mismatched in ('0.1.13.15', '0.1.14.14', '0.1.14.16', '0.1.14'):
            with self.subTest(version=mismatched), self.assertRaisesRegex(SystemExit, 'expected.*0.1.14.15'):
                verify_receipt_version(ET.Element('pkg-info', version=mismatched), self.source)

    def test_missing_receipt_version(self):
        with self.assertRaisesRegex(SystemExit, 'Component receipt version'):
            verify_receipt_version(ET.Element('pkg-info'), self.source)


if __name__ == '__main__':
    unittest.main()
