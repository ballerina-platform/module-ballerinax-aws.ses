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
import ballerinax/aws.auth;

// The smallest timeout, wait time and idle time (in seconds) that `aws:ClientConfig` accepts
const decimal MIN_AWS_DURATION = 0.001d;

const int MAX_AWS_RETRY_COUNT = 100;

// The smallest retry interval (in seconds) that `aws:ClientConfig` accepts: it rounds durations to nanoseconds and
// rejects a zero interval
const decimal MIN_AWS_RETRY_INTERVAL = 0.000000001d;

const int MIN_HTTP_STATUS_CODE = 100;
const int MAX_HTTP_STATUS_CODE = 599;

// The default of `ConnectionConfig.timeout`. A value that is not set must not reach the provider as if it was set
const decimal DEFAULT_TIMEOUT = 30d;

# Maps the HTTP settings of the connector to the `aws:ClientConfig` of the credential provider. The five settings that
# the provider supports (`proxy`, `secureSocket`, `timeout`, `retryConfig` and `poolConfig`) are carried over. Every
# other `ConnectionConfig` field, the `http:ClientSecureSocket` fields that `aws:ClientSecureSocket` does not have
# (`protocol`, `certValidation`, `ciphers`, `shareSession`, `handshakeTimeout`, `sessionTimeout`) and
# `http:RetryConfig.backOffFactor` apply to the connector's own `http:Client` only. A value that has no meaning for the
# provider is left unset, so that its default applies: a `timeout` that is not positive (no timeout for `http:Client`),
# an unlimited pool size, an `interval` or `maxWaitInterval` below one nanosecond, an empty list of `statusCodes`, status codes outside
# 100 to 599, a proxy `password` without a `userName`, and a retry `count` of `0` or below (the whole `retryConfig`). A `count` above 100 is lowered to 100 and a positive `maxWaitInterval` below the `interval` is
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
        // aws:ProxyConfig rejects a password without a user name, which http:ProxyConfig accepts
        if proxy.userName != "" && proxy.password != "" {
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
    // A count of 0 (the default of http:RetryConfig) or below would only turn off the provider's default retries,
    // so the provider keeps them
    if retryConfig is http:RetryConfig && retryConfig.count > 0 {
        // aws:RetryConfig allows 0 to 100 retries
        aws:RetryConfig awsRetry = {count: retryConfig.count > MAX_AWS_RETRY_COUNT ? MAX_AWS_RETRY_COUNT : retryConfig.count};
        if retryConfig.interval >= MIN_AWS_RETRY_INTERVAL {
            awsRetry.interval = retryConfig.interval;
        }
        if retryConfig.maxWaitInterval >= MIN_AWS_RETRY_INTERVAL {
            // aws:RetryConfig rejects an interval above the maximum wait; the wait is then the interval
            awsRetry.maxWaitInterval = retryConfig.maxWaitInterval < retryConfig.interval
                ? retryConfig.interval : retryConfig.maxWaitInterval;
        }
        int[]? statusCodes = retryConfig.statusCodes;
        if statusCodes is int[] {
            // aws:RetryConfig accepts only HTTP status codes (100 to 599)
            int[] httpStatusCodes = statusCodes.filter(code => code >= MIN_HTTP_STATUS_CODE && code <= MAX_HTTP_STATUS_CODE);
            if httpStatusCodes.length() > 0 {
                awsRetry.statusCodes = httpStatusCodes;
            }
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

# Tells whether the credential provider makes network calls of its own for this authentication configuration, and so
# uses the client settings: the STS calls of assume-role and web identity, and the calls of IAM Identity Center (SSO).
# Static keys, profiles, credential processes and the default chain get no client settings, so that settings they
# would never use cannot make the client fail to initialize.
#
# + authConfig - The authentication configuration
# + return - `true` if the provider uses the client settings
isolated function usesClientSettings(auth:AuthConfig authConfig) returns boolean {
    return authConfig is auth:AssumeRoleConfig|auth:WebIdentityConfig|auth:SsoAuthConfig;
}
