import imageDownloadQueueTest from './ImageDownloadQueue.test';
import networkPolicyAndBridgeTest from './NetworkPolicyAndBridge.test';
import siteRulesAndFloorStoreTest from './SiteRulesAndFloorStore.test';
import discourseRichParserTest from './DiscourseRichParser.test';

export default function testsuite(): void {
  networkPolicyAndBridgeTest();
  imageDownloadQueueTest();
  siteRulesAndFloorStoreTest();
  discourseRichParserTest();
}
