<?php

namespace LearnositySdk\Request;

use LearnositySdk\AbstractTestCase;

/**
 * Request-building tests for DataApi and Remote that need no network access.
 */
class RequestMetadataTest extends AbstractTestCase
{
    /**
     * Test that DataApi passes endpoint information to Init for metadata generation
     */
    public function testDataApiPassesEndpointForMetadata()
    {
        // Create a mock Remote to capture the request data
        $mockRemote = new class implements RemoteInterface {
            public $capturedUrl = '';
            public $capturedData = [];

            public function get(string $url, array $data = []): RemoteInterface
            {
                return $this;
            }

            public function post(string $url, array $data = []): RemoteInterface
            {
                $this->capturedUrl = $url;
                $this->capturedData = $data;
                return $this;
            }

            public function request(string $url, array $post = [])
            {
                // Suppress unused parameter warnings - required by interface
                unset($url, $post);
                // Not used in this test
            }

            public function getBody()
            {
                return '{"meta":{"status":true},"data":[]}';
            }

            public function getError(): array
            {
                return ['code' => 0, 'message' => ''];
            }

            public function getHeader(string $type = 'content_type')
            {
                // Suppress unused parameter warning - required by interface
                unset($type);
                return 'application/json';
            }

            public function getSize(bool $format = true)
            {
                // Suppress unused parameter warning - required by interface
                unset($format);
                return 100;
            }

            public function getStatusCode(): int
            {
                return 200;
            }

            public function getTimeTaken(): float
            {
                return 0.1;
            }

            public function json(bool $assoc = true)
            {
                return json_decode($this->getBody(), $assoc);
            }
        };

        $securityPacket = [
            'consumer_key' => 'test_consumer_key',
            'domain' => 'localhost'
        ];

        $requestPacket = ['limit' => 20];
        $endpoint = 'https://data.learnosity.com/v2023.1.lts/itembank/items';

        $dataApi = new DataApi([], $mockRemote);
        $dataApi->request($endpoint, $securityPacket, 'test_secret', $requestPacket, 'get');

        // Verify the request data contains metadata
        $this->assertEquals($endpoint, $mockRemote->capturedUrl);
        $this->assertArrayHasKey('request', $mockRemote->capturedData);

        $decodedRequest = json_decode($mockRemote->capturedData['request'], true);
        $this->assertArrayHasKey('meta', $decodedRequest);
        $this->assertArrayHasKey('consumer', $decodedRequest['meta']);
        $this->assertArrayHasKey('action', $decodedRequest['meta']);
        $this->assertEquals('test_consumer_key', $decodedRequest['meta']['consumer']);
        $this->assertEquals('get_/itembank/items', $decodedRequest['meta']['action']);
    }

    /**
     * Test that metadata headers are added to Data API requests
     */
    public function testMetadataHeadersAddedToDataApiRequests()
    {
        // Test the addMetadataHeaders method directly using reflection
        $remote = new Remote();
        $reflection = new \ReflectionClass($remote);
        $method = $reflection->getMethod('addMetadataHeaders');
        $method->setAccessible(true);

        // Create Data API request data with metadata
        $requestData = [
            'security' => '{"consumer_key":"test_consumer","domain":"localhost"}',
            'request' => '{"meta":{"sdk":{"version":"v1.1.0","lang":"php"},"consumer":"test_consumer","action":"get_/itembank/items"},"limit":100}',
            'action' => 'get'
        ];

        $headers = [];
        $result = $method->invoke($remote, $headers, $requestData);

        // Verify that metadata headers were added
        $consumerHeaderFound = false;
        $actionHeaderFound = false;
        $sdkHeaderFound = false;

        foreach ($result as $header) {
            if (strpos($header, 'X-Learnosity-Consumer: test_consumer') === 0) {
                $consumerHeaderFound = true;
            }
            if (strpos($header, 'X-Learnosity-Action: get_/itembank/items') === 0) {
                $actionHeaderFound = true;
            }
            if (strpos($header, 'X-Learnosity-SDK: PHP:1.1.0') === 0) {
                $sdkHeaderFound = true;
            }
        }

        $this->assertTrue($consumerHeaderFound, 'Consumer header should be added');
        $this->assertTrue($actionHeaderFound, 'Action header should be added');
        $this->assertTrue($sdkHeaderFound, 'SDK header should be added');
    }

    /**
     * Test that metadata headers are not added to non-Data API requests
     */
    public function testMetadataHeadersNotAddedToNonDataApiRequests()
    {
        // Test the addMetadataHeaders method directly using reflection
        $remote = new Remote();
        $reflection = new \ReflectionClass($remote);
        $method = $reflection->getMethod('addMetadataHeaders');
        $method->setAccessible(true);

        // Create non-Data API request data (missing 'request' and 'security' keys)
        $requestData = ['some' => 'data'];

        $headers = [];
        $result = $method->invoke($remote, $headers, $requestData);

        // Verify that no metadata headers were added
        $hasMetadataHeaders = false;
        foreach ($result as $header) {
            if (strpos($header, 'X-Learnosity-Consumer:') !== false
                || strpos($header, 'X-Learnosity-Action:') !== false
                || strpos($header, 'X-Learnosity-SDK:') !== false) {
                $hasMetadataHeaders = true;
                break;
            }
        }
        $this->assertFalse($hasMetadataHeaders, 'No metadata headers should be added to non-Data API requests');
    }
}
