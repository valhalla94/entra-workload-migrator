import unittest
import sys, os, tempfile, json

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '..')))

from agent.inventory import InventoryCollector, WorkloadResource, ServiceAccount

class TestInventoryAgent(unittest.TestCase):
    def test_collect_local(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            collector = InventoryCollector(output_dir=tmpdir)
            resource = collector.collect_local()
            self.assertIsInstance(resource, WorkloadResource)
            self.assertIsNotNone(resource.hostname)
            self.assertGreaterEqual(resource.cpu_cores, 1)

    def test_save_inventory(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            collector = InventoryCollector(output_dir=tmpdir)
            collector.collect_local()
            output_file = collector.save_inventory("test_inventory.json")
            self.assertTrue(output_file.exists())
            
            with open(output_file) as f:
                data = json.load(f)
                self.assertEqual(data["schema_version"], "1.0")
                self.assertEqual(data["resource_count"], 1)

if __name__ == '__main__':
    unittest.main()
