// Copyright (c) 2026, WSO2 LLC. (http://www.wso2.com).
//
// WSO2 LLC. licenses this file to you under the Apache License,
// Version 2.0 (the "License"); you may not use this file except
// in compliance with the License.
// You may obtain a copy of the License at
//
// http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing,
// software distributed under the License is distributed on an
// "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
// KIND, either express or implied.  See the License for the
// specific language governing permissions and limitations
// under the License.

import ballerina/http;
import ballerinax/aws;

// The smallest timeout, wait time and idle time (in seconds) that `aws:ClientConfig` accepts
const decimal MIN_AWS_DURATION = 0.001d;

const int MAX_AWS_RETRY_COUNT = 100;

// The default of `ConnectionConfig.timeout`. A value that is not set must not reach the provider as if it was set
const decimal DEFAULT_TIMEOUT = 30d;

# Maps the HTTP settings of the connector to the `aws:ClientConfig` of the credential provider. The five settings that
# the provider supports (`proxy`, `secureSocket`, `timeout`, `retryConfig` and `poolConfig`) are carried over. Every
# other `ConnectionConfig` field, the `http:ClientSecureSocket` fields that `aws:ClientSecureSocket` does not have
# (`protocol`, `certValidation`, `ciphers`, `shareSession`, `handshakeTimeout`, `sessionTimeout`) and
# `http:RetryConfig.backOffFactor` apply to the connector's own `http:Client` only. A value that has no meaning for the
# provider is left unset, so that its default applies: a `timeout` that is not positive (no timeout for `http:Client`),
# an unlimited pool size, an `interval` or `maxWaitInterval` of `0`, an empty list of `statusCodes` and a negative retry `count`
# (the whole `retryConfig`). A `count` above 100 is lowered to 100 and a `maxWaitInterval` below the `interval` is
# raised to it, which are the limits of `aws:RetryConfig`. A value equal to its default (a `timeout` of 30, the
# default pool `waitTime` and `minEvictableIdleTime`) is not passed on either, so that it does not override the
# provider's own default. So the retry, timeout and pool values that `http:Client` accepts never make the provider fail.
#
# + config - The connector configuration
# + return - The client configuration for the credential provider
isolated function toAwsClientConfig(ConnectionConfig config) returns aws:ClientConfig {
    aws:ClientConfig clientConfig = {};

    http:ProxyConfig? proxy = config.proxy;
    if proxy is http:ProxyConfig {
        aws:ProxyConfig awsProxy = {host: proxy.host, port: proxy.port};
        if proxy.userName != "" {
            awsProxy.userName = proxy.userName;
        }
        if proxy.password != "" {
            awsProxy.password = proxy.password;
        }
        clientConfig.proxy = awsProxy;
    }

    http:ClientSecureSocket? secureSocket = config.secureSocket;
    if secureSocket is http:ClientSecureSocket {
        aws:ClientSecureSocket awsSecureSocket = {
            enable: secureSocket.enable,
            verifyHostName: secureSocket.verifyHostName
        };
        var cert = secureSocket?.cert;
        if cert !is () {
            awsSecureSocket.cert = cert;
        }
        var key = secureSocket?.key;
        if key is http:CertKey {
            aws:CertKey awsKey = {certFile: key.certFile, keyFile: key.keyFile};
            string? keyPassword = key?.keyPassword;
            if keyPassword is string {
                awsKey.keyPassword = keyPassword;
            }
            awsSecureSocket.key = awsKey;
        } else if key !is () {
            awsSecureSocket.key = key;
        }
        clientConfig.secureSocket = awsSecureSocket;
    }

    if config.timeout >= MIN_AWS_DURATION && config.timeout != DEFAULT_TIMEOUT {
        clientConfig.timeout = config.timeout;
    }

    http:RetryConfig? retryConfig = config.retryConfig;
    // A negative count is meaningless: the provider keeps its default retries
    if retryConfig is http:RetryConfig && retryConfig.count >= 0 {
        // aws:RetryConfig allows 0 to 100 retries
        aws:RetryConfig awsRetry = {count: retryConfig.count > MAX_AWS_RETRY_COUNT ? MAX_AWS_RETRY_COUNT : retryConfig.count};
        if retryConfig.interval > 0d {
            awsRetry.interval = retryConfig.interval;
        }
        if retryConfig.maxWaitInterval > 0d {
            // aws:RetryConfig rejects an interval above the maximum wait; the wait is then the interval
            awsRetry.maxWaitInterval = retryConfig.maxWaitInterval < retryConfig.interval
                ? retryConfig.interval : retryConfig.maxWaitInterval;
        }
        int[]? statusCodes = retryConfig.statusCodes;
        if statusCodes is int[] && statusCodes.length() > 0 {
            awsRetry.statusCodes = statusCodes;
        }
        clientConfig.retryConfig = awsRetry;
    }

    http:PoolConfiguration? poolConfig = config.poolConfig;
    if poolConfig is http:PoolConfiguration {
        aws:PoolConfig awsPool = {};
        // A default of http:PoolConfiguration must not reach the provider as if it was set
        http:PoolConfiguration defaultPoolConfig = {};
        if poolConfig.maxActiveConnections > 0 {
            awsPool.maxActiveConnections = poolConfig.maxActiveConnections;
        }
        if poolConfig.waitTime >= MIN_AWS_DURATION && poolConfig.waitTime != defaultPoolConfig.waitTime {
            awsPool.waitTime = poolConfig.waitTime;
        }
        if poolConfig.minEvictableIdleTime >= MIN_AWS_DURATION
                && poolConfig.minEvictableIdleTime != defaultPoolConfig.minEvictableIdleTime {
            awsPool.minEvictableIdleTime = poolConfig.minEvictableIdleTime;
        }
        clientConfig.poolConfig = awsPool;
    }
    return clientConfig;
}
